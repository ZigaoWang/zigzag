import Foundation
import Network
import Testing
import WebKit
import os
@testable import Zigzag

struct PrivateFoldersTests {
    /// Snapshots and back/forward lists are owner-only, including folders an older Zigzag made.
    @Test func snapshotsAndTabStatesAreYoursAlone() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("Private-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base.appendingPathComponent("Old"), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o755])
        func mode(_ url: URL) throws -> Int { (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1 }
        #expect(try mode(Paths.privateDirectory("New", in: base)) == 0o700)
        #expect(try mode(Paths.privateDirectory("Old", in: base)) == 0o700)
        let file = base.appendingPathComponent("New/state")
        try Data("x".utf8).write(to: file, options: .atomic)
        Paths.makePrivate(file)
        #expect(try mode(file) == 0o600)
        #expect(try mode(Paths.tabState) == 0o700)
        #expect(try mode(Paths.snapshots) == 0o700)
    }
}

struct MoveToApplicationsTests {
    /// Quarantine is removed only from copies signed like this app.
    @Test func onlyACopySignedLikeTheAppPasses() throws {
        let app = Bundle.main.bundleURL
        #expect(MoveToApplications.isSigned(like: app, app))
        let fake = FileManager.default.temporaryDirectory.appendingPathComponent("Fake-\(UUID().uuidString).app")
        let macOS = fake.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fake) }
        try Data("#!/bin/sh\n".utf8).write(to: macOS.appendingPathComponent("Fake"))
        #expect(!MoveToApplications.isSigned(like: app, fake))
    }

    /// Stand-ins for Applications with an older Zigzag in it, a disk image with a newer one, and the Trash.
    private struct Places {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Move-\(UUID().uuidString)", isDirectory: true)
        var installed: URL { root.appendingPathComponent("Applications/Zigzag.app", isDirectory: true) }
        var new: URL { root.appendingPathComponent("Disk/Zigzag.app", isDirectory: true) }
        var trashed: URL { root.appendingPathComponent("Trash/Zigzag.app", isDirectory: true) }

        init() throws {
            for (app, version) in [(installed, "old"), (new, "new")] {
                try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
                try Data(version.utf8).write(to: app.appendingPathComponent("version"))
            }
            try FileManager.default.createDirectory(at: trashed.deletingLastPathComponent(), withIntermediateDirectories: true)
        }

        func version(_ app: URL) -> String? { try? String(contentsOf: app.appendingPathComponent("version"), encoding: .utf8) }
        func inApplications() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: installed.deletingLastPathComponent().path)
        }
        func trash(_ app: URL) throws { try FileManager.default.moveItem(at: app, to: trashed) }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    @Test func aMoveReplacesTheZigzagInApplicationsOnceItsCopyIsVerified() throws {
        let places = try Places()
        defer { places.remove() }
        try MoveToApplications.place(places.new, at: places.installed, verify: { copy in
            places.version(copy) == "new" && places.version(places.installed) == "old"
        }, trash: { old in
            #expect(places.version(places.installed) == "new")
            try places.trash(old)
        })
        #expect(places.version(places.installed) == "new")
        #expect(places.version(places.trashed) == "old")
        #expect(try places.inApplications() == ["Zigzag.app"])
        // With none there yet, nothing goes to the Trash.
        try FileManager.default.removeItem(at: places.installed)
        try MoveToApplications.place(places.new, at: places.installed, verify: { _ in true }, trash: { _ in throw CocoaError(.fileNoSuchFile) })
        #expect(places.version(places.installed) == "new")
    }

    @Test func aMoveWhoseCopyOrCheckFailsLeavesTheInstalledZigzag() throws {
        let places = try Places()
        defer { places.remove() }
        let missing = places.root.appendingPathComponent("Disk/Gone.app", isDirectory: true)
        #expect(throws: (any Error).self) {
            try MoveToApplications.place(missing, at: places.installed, verify: { _ in true }, trash: places.trash)
        }
        #expect(throws: PreviousApp.Failure.notSigned) {
            try MoveToApplications.place(places.new, at: places.installed, verify: { _ in false }, trash: places.trash)
        }
        #expect(places.version(places.installed) == "old")
        #expect(try places.inApplications() == ["Zigzag.app"])
        #expect(places.version(places.trashed) == nil)
    }

    @Test func aMoveThatCantFinishPutsTheInstalledZigzagBack() throws {
        let places = try Places()
        defer { places.remove() }
        // The copy is gone by the time it should take its place: the old one never gets to the Trash.
        var trashes = 0
        #expect(throws: (any Error).self) {
            try MoveToApplications.place(places.new, at: places.installed, verify: { copy in
                try? FileManager.default.removeItem(at: copy)
                return true
            }, trash: { _ in trashes += 1 })
        }
        #expect(trashes == 0)
        #expect(places.version(places.installed) == "old")
        // The Trash can't take the old one.
        #expect(throws: (any Error).self) {
            try MoveToApplications.place(places.new, at: places.installed, verify: { _ in true }, trash: { _ in throw CocoaError(.fileWriteNoPermission) })
        }
        #expect(places.version(places.installed) == "old")
        #expect(try places.inApplications() == ["Zigzag.app"])
    }
}

/// Rules that keep pages and extensions inside their lines: which native helpers an extension may start, which
/// sites it may ask for, and where a link in Reader or a PDF may go.
@MainActor
struct SecurityFixesTests {
    private let id = "aeblfdkhhhdcdjpifhhbdiojplfjncoa"

    @Test func nativeHostNamesFollowChromesRule() {
        #expect(NativeMessagingHost.isValidName("com.1password.1password"))
        #expect(NativeMessagingHost.isValidName("com_example.host_2"))
        #expect(!NativeMessagingHost.isValidName(""))
        #expect(!NativeMessagingHost.isValidName("../../../tmp/evil"))
        #expect(!NativeMessagingHost.isValidName("com/example"))
        #expect(!NativeMessagingHost.isValidName("com..example"))
        #expect(!NativeMessagingHost.isValidName(".com.example"))
        #expect(!NativeMessagingHost.isValidName("com.example."))
        #expect(!NativeMessagingHost.isValidName("Com.Example"))
        #expect(!NativeMessagingHost.isValidName("com.example\n"))
        #expect(!NativeMessagingHost.isValidName("com-example"))
    }

    @Test func nativeHostNeedsTheExactOriginAndAProgram() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SecurityFixesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("helper")
        try Data("#!/bin/sh\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let plain = folder.appendingPathComponent("notes.txt")
        try Data("hi".utf8).write(to: plain)
        let origin = "chrome-extension://\(id)/"

        let host = NativeMessagingHost.host(in: ["path": program.path, "allowed_origins": [origin]], for: id)
        #expect(host?.origin == origin)
        #expect(host?.executable.path == program.standardizedFileURL.path)
        // Not listed, or listed only in part: no helper, as in Chrome.
        #expect(NativeMessagingHost.host(in: ["path": program.path, "allowed_origins": ["chrome-extension://other/"]], for: id) == nil)
        #expect(NativeMessagingHost.host(in: ["path": program.path, "allowed_origins": ["chrome-extension://x\(id)/"]], for: id) == nil)
        #expect(NativeMessagingHost.host(in: ["path": program.path], for: id) == nil)
        // A relative path, a file that isn't a program, a folder, or nothing there.
        #expect(NativeMessagingHost.host(in: ["path": "helper", "allowed_origins": [origin]], for: id) == nil)
        #expect(NativeMessagingHost.host(in: ["path": plain.path, "allowed_origins": [origin]], for: id) == nil)
        #expect(NativeMessagingHost.host(in: ["path": folder.path, "allowed_origins": [origin]], for: id) == nil)
        #expect(NativeMessagingHost.host(in: ["path": folder.appendingPathComponent("gone").path, "allowed_origins": [origin]], for: id) == nil)
    }

    /// A helper made of `script`, in a folder of its own.
    private func helper(_ script: String) throws -> (NativeMessagingHost, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SecurityFixesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("helper")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        return (NativeMessagingHost(executable: program, origin: "chrome-extension://\(id)/", extensionID: id), folder)
    }

    /// Waits up to `seconds` for the one-off message's answer.
    private func answer(_ host: NativeMessagingHost, _ message: Any, seconds: Double) async -> String? {
        var said: String?
        host.sendOnce(message) { _, error in said = error?.localizedDescription ?? "answered" }
        for _ in 0..<Int(seconds * 20) where said == nil { try? await Task.sleep(for: .milliseconds(50)) }
        return said
    }

    /// A helper that never reads: writing to it doesn't hold up the app, and past the limit it ends.
    @Test func aHelperThatDoesntReadNeverStallsTheApp() async throws {
        let (host, folder) = try helper("exec sleep 20")
        defer { try? FileManager.default.removeItem(at: folder) }
        let started = Date()
        var said: String?
        // Far more than a pipe holds, so a write on the main thread would block here.
        host.sendOnce(String(repeating: "x", count: 4_000_000)) { _, error in said = error?.localizedDescription }
        #expect(Date().timeIntervalSince(started) < 1)
        #expect(said == nil)
        let (other, otherFolder) = try helper("exec sleep 20")
        defer { try? FileManager.default.removeItem(at: otherFolder) }
        #expect(await answer(other, String(repeating: "x", count: NativeMessagingHost.pendingLimit), seconds: 2) == "Native host has exited.")
        NativeMessagingHost.terminateAll()
    }

    /// A message from a helper over 1 MB ends it, as in Chrome, without waiting for the rest.
    @Test func aHelpersMessageOver1MBEndsIt() async throws {
        // A length of 2 MB, then nothing.
        let (host, folder) = try helper("printf '\\000\\000\\040\\000'; exec sleep 20")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(await answer(host, "hi", seconds: 5) == "Native host has exited.")
    }

    @Test func manifestLookupRefusesBadNames() {
        #expect(NativeMessagingHost.manifest(named: "../../../../../etc/hosts") == nil)
        #expect(NativeMessagingHost.manifest(named: "/tmp/evil") == nil)
    }

    @Test func hostFoldersCoverWhere1PasswordWrites() {
        let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
        let paths = NativeMessagingHost.searchFolders(home: home).map(\.path)
        let support = "/Users/someone/Library/Application Support/"
        for browser in ["Google/Chrome", "Google/Chrome Beta", "Google/Chrome Dev", "Google/Chrome Canary",
                        "Microsoft Edge", "Microsoft Edge Beta", "Microsoft Edge Dev", "Microsoft Edge Canary",
                        "Vivaldi", "Vivaldi Snapshot", "Arc/User Data"] {
            #expect(paths.contains(support + browser + "/NativeMessagingHosts"), "\(browser)")
        }
        #expect(paths.first == support + "Google/Chrome/NativeMessagingHosts")
        #expect(paths.last == "/Library/Google/Chrome/NativeMessagingHosts")
        // Firefox's manifests list Firefox add-ons, not Chrome origins.
        #expect(!paths.contains { $0.contains("Mozilla") })
    }

    @Test func manifestIsFoundInAnyFolderFirstOneWins() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SecurityFixesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("chrome"), second = root.appendingPathComponent("arc")
        for dir in [first, second] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        try Data(#"{"path": "/arc"}"#.utf8).write(to: second.appendingPathComponent("com.example.host.json"))
        #expect(NativeMessagingHost.manifest(named: "com.example.host", in: [first, second])?["path"] as? String == "/arc")
        try Data(#"{"path": "/chrome"}"#.utf8).write(to: first.appendingPathComponent("com.example.host.json"))
        #expect(NativeMessagingHost.manifest(named: "com.example.host", in: [first, second])?["path"] as? String == "/chrome")
        #expect(NativeMessagingHost.manifest(named: "com.example.other", in: [first, second]) == nil)
        #expect(NativeMessagingHost.manifest(named: "../arc/com.example.host", in: [first]) == nil)
    }

    @Test func hostFoldersCoverWhereBitwardenWrites() {
        let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
        let paths = NativeMessagingHost.searchFolders(home: home).map(\.path)
        let support = "/Users/someone/Library/Application Support/"
        for browser in ["Google/Chrome", "Chromium", "Microsoft Edge", "BraveSoftware/Brave-Browser",
                        "BraveSoftware/Brave-Browser-Beta", "BraveSoftware/Brave-Browser-Nightly", "Vivaldi"] {
            #expect(paths.contains(support + browser + "/NativeMessagingHosts"), "\(browser)")
        }
    }

    @Test func aStaleManifestInOneFolderGivesWayToAWorkingOne() throws {
        // An old app's manifest left in Chrome's folder, the current one in Edge's: the one that works is used (#484).
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SecurityFixesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let chrome = root.appendingPathComponent("chrome"), edge = root.appendingPathComponent("edge")
        for dir in [chrome, edge] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        let program = root.appendingPathComponent("desktop_proxy")
        try Data("#!/bin/sh\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let origin = "chrome-extension://\(id)/"
        let manifest = { (path: String, origins: [String]) in
            try JSONSerialization.data(withJSONObject: ["name": "com.8bit.bitwarden", "path": path, "type": "stdio", "allowed_origins": origins])
        }
        try manifest(root.appendingPathComponent("gone").path, [origin]).write(to: chrome.appendingPathComponent("com.8bit.bitwarden.json"))
        try manifest(program.path, [origin]).write(to: edge.appendingPathComponent("com.8bit.bitwarden.json"))
        #expect(NativeMessagingHost.host(named: "com.8bit.bitwarden", for: id, in: [chrome, edge])?.executable.path == program.standardizedFileURL.path)
        // One that doesn't list this extension gives way too; none that works is no host.
        try manifest(program.path, ["chrome-extension://other/"]).write(to: chrome.appendingPathComponent("com.8bit.bitwarden.json"))
        #expect(NativeMessagingHost.host(named: "com.8bit.bitwarden", for: id, in: [chrome, edge]) != nil)
        #expect(NativeMessagingHost.host(named: "com.8bit.bitwarden", for: id, in: [chrome]) == nil)
        #expect(NativeMessagingHost.host(named: "../edge/com.8bit.bitwarden", for: id, in: [chrome]) == nil)
    }

    @Test func aHostIsStartedAsChromeStartsOne() async throws {
        // A fake host speaking Chrome's protocol: it answers with what it was started with and echoes the message.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SecurityFixesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("fake_host")
        try Data(#"""
        #!/usr/bin/perl
        use strict; use Cwd;
        binmode STDIN; binmode STDOUT; $| = 1;
        read(STDIN, my $length, 4) == 4 or exit 1;
        read(STDIN, my $body, unpack("L<", $length));
        my $reply = '{"args":' . scalar(@ARGV) . ',"origin":"' . $ARGV[0] . '","cwd":"' . getcwd() . '","echo":' . $body . '}';
        print pack("L<", length($reply)) . $reply;
        """#.utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let origin = "chrome-extension://\(id)/"
        let host = NativeMessagingHost(executable: program, origin: origin, extensionID: id)
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            host.sendOnce(["command": "probe", "n": 1]) { response, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: (try? JSONSerialization.data(withJSONObject: response ?? [:])) ?? Data())
            }
        }
        let reply = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(reply["args"] as? Int == 1)
        #expect(reply["origin"] as? String == origin)
        #expect((reply["cwd"] as? String).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == folder.resolvingSymlinksInPath().path)
        #expect((reply["echo"] as? [String: Any])?["command"] as? String == "probe")
    }

    @Test func optionalPermissionsAreAskedForOnlyAfterAUse() {
        let declared: Set<String> = ["storage", "downloads", "idle"]
        func answer(_ names: Set<String>, missing: Set<String>, asked: Set<String>, used: Bool) -> Bool? {
            ExtensionHost.requestAnswer(names, declared: declared, missing: missing, asked: asked, recentGesture: used)
        }
        // Held already, or one Chrome grants quietly: yes without asking.
        #expect(answer(["downloads"], missing: [], asked: [], used: false) == true)
        #expect(answer(["idle"], missing: ["idle"], asked: [], used: false) == true)
        // Asked for with no recent use, or never listed in the manifest: no.
        #expect(answer(["downloads"], missing: ["downloads"], asked: ["downloads"], used: true) == nil)
        #expect(answer(["downloads"], missing: ["downloads"], asked: ["downloads"], used: false) == false)
        #expect(answer(["downloads", "history"], missing: ["history"], asked: ["history"], used: true) == false)
    }

    @Test func extensionSiteRequestsStayWithinAccess() throws {
        let pattern = { (s: String) in try WKWebExtension.MatchPattern(string: s) }
        let all = try pattern("<all_urls>")
        let github = try pattern("*://*.github.com/*")
        let api = try pattern("https://api.github.com/*")
        let example = try pattern("*://example.com/*")

        // Only sites I list (github.com): asking for everything, or another site, gets nothing.
        let listed = ExtensionHost.patternsWithinAccess([all, api, example], granted: [github], denied: [])
        #expect(listed == [api])
        // Approved for every site: anything inside that is fine, except a site where extensions are off.
        let everywhere = ExtensionHost.patternsWithinAccess([api, example], granted: [all], denied: [github])
        #expect(everywhere == [example])
        // Nothing granted yet ("when I click it", before a click): nothing.
        #expect(ExtensionHost.patternsWithinAccess([all, api], granted: [], denied: []).isEmpty)
    }

    @Test func readerAndPDFLinksOnlyBrowseTheWeb() throws {
        let url = { (s: String) in try #require(URL(string: s)) }
        #expect(Reader.route(for: try url("https://example.com/a")) == .browse)
        #expect(Reader.route(for: try url("HTTP://example.com")) == .browse)
        #expect(Reader.route(for: try url("file:///etc/passwd")) == .ignore)
        #expect(Reader.route(for: try url("javascript:alert(1)")) == .ignore)
        #expect(Reader.route(for: try url("data:text/html,hi")) == .ignore)
        #expect(Reader.route(for: try url("about:blank")) == .ignore)
        #expect(Reader.route(for: try url("zigzag://settings")) == .ignore)
        #expect(Reader.route(for: try url("mailto:a@example.com")) == .externalApp)
        #expect(Reader.route(for: try url("zoommtg://zoom.us/join")) == .externalApp)
    }

    @Test func pagesCantOpenZigzagsOwnPagesInNewWindows() throws {
        // window.open, target=_blank or Open Link in New Tab onto Settings or History: refused, in any case.
        #expect(!Tab.mayOpenInNewWebView(URL(string: "zigzag://settings/privacy")))
        #expect(!Tab.mayOpenInNewWebView(URL(string: "ZIGZAG://settings/extensions")))
        #expect(!Tab.mayOpenInNewWebView(URL(string: "zigzag://history")))
        #expect(Tab.mayOpenInNewWebView(URL(string: "https://example.com/")))
        #expect(Tab.mayOpenInNewWebView(URL(string: "about:blank")))
        #expect(Tab.mayOpenInNewWebView(nil))
    }

    @Test func aTabAPageOpenedShowsNoAddressUntilItsPageArrives() throws {
        // WebKit makes the web view and loads the page's address itself: nothing is named until that page commits,
        // as the page that opened it can write into it meanwhile.
        let requested = try #require(URL(string: "https://www.google.com/generate_204"))
        let opened = Tab(url: requested, spaceID: UUID(), configuration: WKWebViewConfiguration())
        #expect(opened.url == nil)
        #expect(opened.displayTitle != "www.google.com")
        // Zigzag's own tab for an address shows it at once, as it always has.
        #expect(Tab(url: requested, spaceID: UUID()).url == requested)
        // Settings asked for that way never shows.
        let settings = Tab(url: URL(string: "zigzag://settings/privacy"), spaceID: UUID(), configuration: WKWebViewConfiguration())
        #expect(settings.url == nil && settings.settingsView == nil)
    }

    /// The address is the page's you see until the next one arrives, also when a load takes another's place (#1057).
    @Test(arguments: ["127.0.0.1", "localhost"])
    func theAddressIsThePagesUntilAnotherArrives(host: String) async throws {
        try await onAPage { tab, webView, site, asked in
            let page = site.appendingPathComponent("page"), port = try #require(site.port)
            _ = try await webView.evaluateJavaScript("location = '/slow'; ''")
            #expect(try await asked("/slow"))
            #expect(tab.url == page)
            _ = try await webView.evaluateJavaScript("location = 'http://\(host):\(port)/held'; ''")
            #expect(try await asked("/held"))
            // The first one has been called off by now.
            try await Task.sleep(for: .milliseconds(300))
            #expect(tab.url == page)
            _ = try await webView.evaluateJavaScript("location = '/next'; ''")
            for _ in 0..<100 where webView.title != "/next" || webView.isLoading { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.url == site.appendingPathComponent("next"))
        }
    }

    /// The same when Zigzag does the load for the page: a new-tab link that stays in a Mini over the page, or a page
    /// asked for again as another browser (#1057).
    @Test(arguments: [false, true])
    func theAddressWaitsForALoadDoneForThePage(askedAgain: Bool) async throws {
        try await onAPage { tab, webView, site, asked in
            if askedAgain {
                webView.customUserAgent = DeveloperState.UserAgent.iPhone.string
                _ = try await webView.evaluateJavaScript("location = '/held'; ''")
            } else {
                tab.load(site.appendingPathComponent("held"), by: .page)
            }
            #expect(try await asked("/held"))
            #expect(tab.url == site.appendingPathComponent("page"))
        }
    }

    /// The same while the page changes its own address in place (#1057).
    @Test func aPageChangingItsAddressKeepsTheNextOneWaiting() async throws {
        try await onAPage { tab, webView, site, asked in
            let port = try #require(site.port)
            _ = try await webView.evaluateJavaScript("location = 'http://localhost:\(port)/held'; ''")
            // From here: WebKit slows the timers of a page out of sight. It refuses a page's changes past 100.
            let changes = Task {
                for n in 1...90 where !Task.isCancelled {
                    _ = try? await webView.evaluateJavaScript("history.replaceState(null, '', '/page?\(n)'); ''")
                    try? await Task.sleep(for: .milliseconds(5))
                }
            }
            #expect(try await asked("/held"))
            changes.cancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(tab.url?.host() == "127.0.0.1" && tab.url?.path() == "/page" && tab.url?.query() != nil)
        }
    }

    /// Runs `body` with a tab on /page of a server on this Mac that answers only /page and /next. `asked` waits for a
    /// path to be asked for.
    private func onAPage(_ body: (Tab, WKWebView, URL, (String) async throws -> Bool) async throws -> Void) async throws {
        let paths = OSAllocatedUnfairLock(initialState: [String]())
        let server = try LocalPageServer { _, path in
            paths.withLock { $0.append(path) }
            return ["/page", "/next"].contains(path) ? .html("<!doctype html><title>\(path)</title>") : nil
        }
        let site = try await server.start()
        defer { server.stop() }
        let tab = Tab(url: site.appendingPathComponent("page"), spaceID: UUID())
        defer { tab.close() }
        let webView = tab.ensureWebView()
        for _ in 0..<200 where webView.title != "/page" || webView.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        #expect(webView.title == "/page")
        try await body(tab, webView, site) { path in
            for _ in 0..<100 where !paths.withLock({ $0.contains(path) }) { try await Task.sleep(for: .milliseconds(50)) }
            return paths.withLock { $0.contains(path) }
        }
    }

    @Test func onlyZigzagTakesATabBackToItsOwnPages() {
        // Back or Forward onto Settings: only when Zigzag started it, never a page's history.back().
        #expect(Tab.mayGoToInternalPage(ownLoad: false, ownHistory: true, isBackForward: true, fromInternalPage: false))
        #expect(!Tab.mayGoToInternalPage(ownLoad: false, ownHistory: false, isBackForward: true, fromInternalPage: false))
        #expect(!Tab.mayGoToInternalPage(ownLoad: false, ownHistory: false, isBackForward: true, fromInternalPage: true))
        // Zigzag's own load, and a link from one of its pages to another.
        #expect(Tab.mayGoToInternalPage(ownLoad: true, ownHistory: false, isBackForward: false, fromInternalPage: false))
        #expect(Tab.mayGoToInternalPage(ownLoad: false, ownHistory: false, isBackForward: false, fromInternalPage: true))
        // A website sending the tab there.
        #expect(!Tab.mayGoToInternalPage(ownLoad: false, ownHistory: false, isBackForward: false, fromInternalPage: false))
    }

    @Test func visitAnywayNeedsAClickOnThatWarning() throws {
        func click(main: Bool = true, source: Bool = true, same: Bool = true, user: Bool = true, page: String? = "router.local",
                   warned: String? = "router.local") -> Bool {
            Tab.isClickOnWarning(targetsMainFrame: main, sourceIsMainFrame: source, sameWebView: same, userInitiated: user,
                                 pageHost: page, warnedHost: warned)
        }
        #expect(click())
        // The window that opened the tab, a script with no click, a frame, or another host's page.
        #expect(!click(same: false))
        #expect(!click(user: false))
        #expect(!click(source: false))
        #expect(!click(main: false))
        #expect(!click(page: "bank.com"))
        #expect(!click(page: nil, warned: nil))
        // Each warning has its own nonce: a link read off one warning opens nothing on the next.
        let first = CertificateExceptions.makeNonce(), second = CertificateExceptions.makeNonce()
        #expect(first != second)
        let page = try #require(URL(string: "https://router.local/"))
        let link = try #require(CertificateExceptions.proceedLink(for: page, nonce: first))
        #expect(CertificateExceptions.destination(of: link, warnedHost: "router.local", nonce: second) == nil)
    }

    @Test func aLooseDownloadReadsOnlyItselfInAnyDownloadsFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReadAccess-\(UUID().uuidString)")
        let chosen = root.appendingPathComponent("My Downloads")
        let project = root.appendingPathComponent("site")
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = [root.appendingPathComponent("Downloads"), chosen]

        // Loose in the folder Settings saves downloads to: the file alone, not everything beside it.
        let loose = chosen.appendingPathComponent("invoice.html")
        #expect(Tab.readAccess(for: loose, downloadFolders: folders).path == loose.path)
        // Saved as a whole page, with its own folder of pictures: the folder, so it shows.
        let page = chosen.appendingPathComponent("article.html")
        try FileManager.default.createDirectory(at: chosen.appendingPathComponent("article_files"), withIntermediateDirectories: true)
        #expect(Tab.readAccess(for: page, downloadFolders: folders).path == chosen.path)
        // Anywhere else: its folder, as before.
        let index = project.appendingPathComponent("index.html")
        #expect(Tab.readAccess(for: index, downloadFolders: folders).path == project.path)
    }

    /// A page directly in or above the home folder gets read access to itself only, not every file.
    @Test func aPageInTheHomeFolderOrAboveReadsOnlyItself() {
        let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
        for path in ["/Users/someone/page.html", "/Users/page.html", "/page.html"] {
            let file = URL(fileURLWithPath: path)
            #expect(Tab.readAccess(for: file, downloadFolders: [], home: home).path == file.path)
        }
        // In its own folder there: that folder, as before.
        let site = URL(fileURLWithPath: "/Users/someone/site/index.html")
        #expect(Tab.readAccess(for: site, downloadFolders: [], home: home).path == "/Users/someone/site")
        // A sibling path with the same prefix is a different folder.
        let other = URL(fileURLWithPath: "/Users/someone2/index.html")
        #expect(Tab.readAccess(for: other, downloadFolders: [], home: home).path == "/Users/someone2")
    }
}

/// Site permissions are kept per origin (scheme, host and port), never per host: an answer given to
/// http://localhost:62699 must not let in http://localhost:62700 or https://localhost:62699.
@MainActor
@Suite(.serialized)
struct SiteOriginPermissionTests {
    private func url(_ string: String) throws -> URL { try #require(URL(string: string)) }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "zigzag-permissions-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(suite)
        }
        try body(defaults)
    }

    @Test func originLeavesOutOnlyTheSchemesOwnPort() throws {
        #expect(SiteOrigin.of(try url("https://example.com/a?b")) == "https://example.com")
        #expect(SiteOrigin.of(try url("https://example.com:443/")) == "https://example.com")
        #expect(SiteOrigin.of(try url("http://example.com:80/")) == "http://example.com")
        #expect(SiteOrigin.of(try url("https://example.com:80/")) == "https://example.com:80")
        #expect(SiteOrigin.of(try url("http://example.com:443/")) == "http://example.com:443")
        #expect(SiteOrigin.of(try url("http://localhost:62699/")) == "http://localhost:62699")
        #expect(SiteOrigin.of(try url("https://localhost:62699/")) == "https://localhost:62699")
        #expect(SiteOrigin.of(try url("HTTPS://WWW.Example.COM/")) == "https://www.example.com")
        #expect(SiteOrigin.of(try url("http://[::1]:8080/")) == "http://[::1]:8080")
        #expect(SiteOrigin.of(try url("http://[::1]/")) == "http://[::1]")
        #expect(SiteOrigin.make(scheme: "https", host: "::1", port: 0) == "https://[::1]")
        #expect(SiteOrigin.make(scheme: "https", host: "[::1]", port: 8443) == "https://[::1]:8443")
        #expect(SiteOrigin.make(scheme: "HTTP", host: "LOCALHOST", port: 80) == "http://localhost")
        #expect(SiteOrigin.of(try url("blob:https://example.com/0a1b")) == "https://example.com")
        #expect(SiteOrigin.of(try url("webkit-extension://abcdef/popup.html")) == "webkit-extension://abcdef")
    }

    @Test func pagesWithNoHostHaveNoOrigin() throws {
        #expect(SiteOrigin.of(try url("file:///Users/me/page.html")) == nil)
        #expect(SiteOrigin.of(try url("about:blank")) == nil)
        #expect(SiteOrigin.of(try url("data:text/html,hi")) == nil)
        #expect(SiteOrigin.of(nil as URL?) == nil)
        #expect(SiteOrigin.make(scheme: "file", host: "", port: nil) == nil)
        #expect(SiteOrigin.make(scheme: "", host: "example.com", port: nil) == nil)
        #expect(SiteOrigin.make(scheme: "https", host: "a|b", port: nil) == nil)
    }

    @Test func labelsTellPortsAndSchemesApart() {
        #expect(SiteOrigin.label("https://example.com") == "example.com")
        #expect(SiteOrigin.label("https://localhost:8443") == "localhost:8443")
        #expect(SiteOrigin.label("http://localhost:62700") == "http://localhost:62700")
        #expect(SiteOrigin.label("http://example.com") == "http://example.com")
        #expect(SiteOrigin.label("http://localhost:62699") != SiteOrigin.label("http://localhost:62700"))
        #expect(SiteOrigin.label("http://localhost:62699") != SiteOrigin.label("https://localhost:62699"))
        for origin in ["https://example.com", "http://example.com", "https://localhost:8443", "http://[::1]:81"] {
            #expect(SiteOrigin.origin(fromLabel: SiteOrigin.label(origin)) == origin)
        }
    }

    @Test func anAnswerStaysWithItsOrigin() throws {
        try withDefaults { _ in
            let asked = "http://localhost:62699"
            for type in [WKMediaCaptureType.camera, .microphone, .cameraAndMicrophone] {
                SitePermissions.remember(true, origin: asked, type: type, profile: Profile.defaultID)
            }
            SitePermissions.setNotifications(true, origin: asked, profile: Profile.defaultID)
            SitePermissions.setPopups(true, origin: asked, profile: Profile.defaultID)
            SitePermissions.allowOpeningApp(origin: asked, scheme: "zoommtg", profile: Profile.defaultID)
            for other in ["http://localhost:62700", "https://localhost:62699", "http://localhost", "https://localhost", "http://127.0.0.1:62699"] {
                for type in [WKMediaCaptureType.camera, .microphone, .cameraAndMicrophone] {
                    #expect(SitePermissions.decision(origin: other, type: type, profile: Profile.defaultID) == nil)
                }
                #expect(SitePermissions.notifications(origin: other, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.location(origin: other, profile: Profile.defaultID) == nil)
                #expect(!SitePermissions.popups(origin: other, profile: Profile.defaultID))
                #expect(!SitePermissions.opensApp(origin: other, scheme: "zoommtg", profile: Profile.defaultID))
                #expect(SitePermissions.choices(origin: other, profile: Profile.defaultID).isEmpty)
            }
            #expect(SitePermissions.decision(origin: asked, type: .microphone, profile: Profile.defaultID) == true)
            #expect(SitePermissions.notifications(origin: asked, profile: Profile.defaultID) == true)
            #expect(SitePermissions.popups(origin: asked, profile: Profile.defaultID))
            #expect(SitePermissions.opensApp(origin: asked, scheme: "zoommtg", profile: Profile.defaultID))
            #expect(SitePermissions.notificationDecisions(profile: Profile.defaultID) == [asked: true])
            #expect(SitePermissions.sites(profile: Profile.defaultID) == [asked])
            // A shorter port that starts the same is another site too.
            #expect(SitePermissions.choices(origin: "http://localhost:6269", profile: Profile.defaultID).isEmpty)
            SitePermissions.forgetEverything(origin: "http://localhost:6269", profile: Profile.defaultID)
            #expect(SitePermissions.sites(profile: Profile.defaultID) == [asked])
            SitePermissions.forgetEverything(origin: asked, profile: Profile.defaultID)
            #expect(SitePermissions.sites(profile: Profile.defaultID).isEmpty)
        }
    }

    @Test func oldHostOnlyAllowsAreDroppedAndDenialsKeptForHttps() throws {
        try withDefaults { defaults in
            defaults.set(["localhost|microphone": true, "localhost|camera": false, "example.com|location": true,
                          "example.com|notifications": false, "zoom.us|app:zoommtg": true, "x.com|popups": true,
                          "https://kept.com|camera": true, "https://example.com|notifications": true], forKey: "SitePermissions")
            defaults.set(true, forKey: "UnrelatedSetting")
            SitePermissions.migrateHostOnlyAnswers(profile: Profile.defaultID)
            let now = defaults.dictionary(forKey: "SitePermissions") as? [String: Bool]
            // Existing origin answers are kept; a host-only denial is kept for its https site, an allow isn't.
            #expect(now == ["https://localhost|camera": false, "https://kept.com|camera": true, "https://example.com|notifications": true])
            #expect(SitePermissions.decision(origin: "http://localhost", type: .microphone, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.decision(origin: "https://localhost", type: .microphone, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.decision(origin: "http://localhost", type: .camera, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.location(origin: "https://example.com", profile: Profile.defaultID) == nil)
            #expect(!SitePermissions.popups(origin: "https://x.com", profile: Profile.defaultID))
            #expect(!SitePermissions.opensApp(origin: "https://zoom.us", scheme: "zoommtg", profile: Profile.defaultID))
            #expect(defaults.bool(forKey: "UnrelatedSetting"))
            // Once is enough: again, nothing changes.
            SitePermissions.migrateHostOnlyAnswers(profile: Profile.defaultID)
            #expect(defaults.dictionary(forKey: "SitePermissions") as? [String: Bool] == now)
        }
    }

    @Test func migratingNothingWritesNothing() throws {
        try withDefaults { defaults in
            SitePermissions.migrateHostOnlyAnswers(profile: Profile.defaultID)
            #expect(defaults.object(forKey: "SitePermissions") == nil)
        }
    }
}

/// A frame from another site asks as itself on that page only: what it was told on one site never lets it in on
/// another, nor on its own site.
@Suite(.serialized)
@MainActor
struct EmbeddedPermissionTests {
    private func withDefaults(_ body: () throws -> Void) throws {
        let suite = "zigzag-embedded-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(suite)
        }
        try body()
    }

    @Test func aFrameOnItsOwnSiteAsksAsThePage() {
        #expect(SitePermissions.answerKey(frame: "https://meet.example", page: "https://meet.example") == "https://meet.example")
        #expect(SitePermissions.answerKey(frame: "https://meet.example", page: "https://news.example") == "https://news.example|embed:https://meet.example")
        #expect(SitePermissions.answerKey(frame: "https://meet.example", page: nil) == nil)
        #expect(SitePermissions.answerKey(frame: nil, page: "https://news.example") == nil)
    }

    @Test func anEmbeddedAnswerStaysOnItsPage() throws {
        try withDefaults {
            let frame = "https://meet.example", news = "https://news.example"
            // Allowed on its own site, it still asks when another site frames it.
            SitePermissions.remember(true, origin: frame, type: .camera, profile: Profile.defaultID)
            let embedded = try #require(SitePermissions.answerKey(frame: frame, page: news))
            #expect(SitePermissions.decision(origin: embedded, type: .camera, profile: Profile.defaultID) == nil)
            // Allowed framed by one site, it asks framed by another, and on its own site.
            SitePermissions.remember(true, origin: embedded, type: .microphone, profile: Profile.defaultID)
            let elsewhere = try #require(SitePermissions.answerKey(frame: frame, page: "https://evil.example"))
            #expect(SitePermissions.decision(origin: elsewhere, type: .microphone, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.decision(origin: frame, type: .microphone, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.decision(origin: news, type: .microphone, profile: Profile.defaultID) == nil)
            // Kept under the page: it's the page's row, and forgetting the page forgets it.
            #expect(SitePermissions.sites(profile: Profile.defaultID) == [frame, news])
            #expect(SitePermissions.mediaDecisions(origin: news, profile: Profile.defaultID) == [true])
            #expect(SitePermissions.mediaDecisions(origin: frame, profile: Profile.defaultID) == [true])
            SitePermissions.forget(origin: news, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: embedded, type: .microphone, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.decision(origin: frame, type: .camera, profile: Profile.defaultID) == true)
            SitePermissions.remember(false, origin: embedded, type: .camera, profile: Profile.defaultID)
            SitePermissions.forgetEverything(origin: news, profile: Profile.defaultID)
            #expect(SitePermissions.sites(profile: Profile.defaultID) == [frame])
        }
    }

    @Test func embeddedLocationIsForgottenWithThePage() throws {
        try withDefaults {
            let embedded = try #require(SitePermissions.answerKey(frame: "https://maps.example", page: "https://shop.example"))
            SitePermissions.defaults.set(["\(embedded)|location": true, "https://maps.example|location": false], forKey: "SitePermissions")
            #expect(SitePermissions.locationDecisions(origin: "https://shop.example", profile: Profile.defaultID) == [true])
            #expect(SitePermissions.location(origin: "https://shop.example", profile: Profile.defaultID) == nil)
            SitePermissions.forgetLocation(origin: "https://shop.example", profile: Profile.defaultID)
            #expect(SitePermissions.locationDecisions(origin: "https://shop.example", profile: Profile.defaultID).isEmpty)
            #expect(SitePermissions.location(origin: "https://maps.example", profile: Profile.defaultID) == false)
        }
    }

    @Test func theQuestionNamesTheFrameAndThePage() {
        #expect(SitePermissions.askerName(frame: "https://meet.example", page: "https://meet.example") == "meet.example")
        let both = SitePermissions.askerName(frame: "https://meet.example", page: "http://localhost:3000")
        #expect(both.contains("meet.example") && both.contains("http://localhost:3000"))
        #expect(SitePermissions.askerName(frame: "https://meet.example", page: nil).contains("meet.example"))
    }
}

/// Pop-up notices, toasts' actions, notification icons and pop-up headers: what a page can't use against you.
@MainActor
struct PageNoticeTests {
    @Test func aToastsActionWaitsAHalfSecond() {
        let shown = Date()
        #expect(!Toast.acceptsAction(shownAt: shown, now: shown))
        #expect(!Toast.acceptsAction(shownAt: shown, now: shown.addingTimeInterval(0.4)))
        #expect(Toast.acceptsAction(shownAt: shown, now: shown.addingTimeInterval(0.6)))
    }

    @Test func iconsComeOnlyFromPublicAddresses() {
        for address in ["127.0.0.1", "127.1.2.3", "10.0.0.1", "172.16.0.1", "172.31.255.255", "192.168.1.1", "169.254.169.254",
                        "0.0.0.0", "100.64.0.1", "224.0.0.1", "255.255.255.255", "::1", "::", "[::1]", "fe80::1", "fc00::1",
                        "fd12:3456::1", "ff02::1", "::ffff:127.0.0.1", "::ffff:192.168.0.1", "64:ff9b::a00:1", "2002:c0a8:101::1",
                        "not an address", ""] {
            #expect(!IconAddress.isPublic(address), "\(address)")
        }
        for address in ["8.8.8.8", "93.184.216.34", "172.32.0.1", "192.169.0.1", "2606:4700::1111", "::ffff:8.8.8.8"] {
            #expect(IconAddress.isPublic(address), "\(address)")
        }
        for name in ["localhost", "LOCALHOST.", "app.localhost", "printer.local", "router.home.arpa", "db.internal", "", "router", "router.lan", "nas.home"] {
            #expect(!IconAddress.isPublicName(name), "\(name)")
        }
        #expect(IconAddress.isPublicName("cdn.example.com"))
    }

    @Test func iconsAreFetchedOnlyOverTheWeb() async throws {
        for text in ["http://127.0.0.1/icon.png", "https://[::1]/icon.png", "http://localhost:8080/icon.png", "http://192.168.1.1/x.png",
                     "file:///etc/hosts", "ftp://8.8.8.8/x.png", "http://169.254.169.254/latest", "http://127.1/x.png", "http://2130706433/x.png"] {
            let url = try #require(URL(string: text))
            #expect(await !IconAddress.mayFetch(url), "\(text)")
        }
        #expect(await IconAddress.mayFetch(try #require(URL(string: "https://8.8.8.8/icon.png"))))
    }

    /// Concurrent requests for one host share one DNS lookup.
    @Test func oneLookupAHostAtATime() async {
        let host = "coalesce-\(UUID().uuidString).example"
        let count = OSAllocatedUnfairLock(initialState: 0)
        let resolver: @Sendable (String) -> [[UInt8]] = { _ in
            count.withLock { $0 += 1 }
            Thread.sleep(forTimeInterval: 0.2)
            return [[8, 8, 8, 8]]
        }
        let answers = await withTaskGroup(of: [[UInt8]].self) { group in
            for _ in 0..<8 { group.addTask { await IconAddress.addresses(of: host, resolver: resolver) } }
            var all: [[[UInt8]]] = []
            for await found in group { all.append(found) }
            return all
        }
        #expect(answers.count == 8 && answers.allSatisfy { $0 == [[8, 8, 8, 8]] })
        #expect(count.withLock { $0 } == 1)
        // Cached: no new lookup.
        _ = await IconAddress.addresses(of: host, resolver: resolver)
        #expect(count.withLock { $0 } == 1)
    }

    @Test func popupHeaderNamesASiteOnlyWhenThereIsOne() {
        #expect(PopupHeaderView.site(of: URL(string: "https://accounts.example.com/signin")) == "accounts.example.com")
        #expect(PopupHeaderView.site(of: URL(string: "https://accounts.example.com:81/")) == "accounts.example.com:81")
        #expect(PopupHeaderView.site(of: URL(string: "blob:https://pay.example/0a1b-2c3d")) == "pay.example")
        #expect(PopupHeaderView.site(of: URL(string: "blob:http://localhost:3000/0a1b")) == "localhost:3000")
        #expect(PopupHeaderView.site(of: URL(string: "data:text/html,hi")) == nil)
        #expect(PopupHeaderView.site(of: URL(string: "about:blank")) == nil)
        #expect(PopupHeaderView.site(of: URL(string: "blob:null/0a1b")) == nil)
        #expect(PopupHeaderView.site(of: nil) == nil)
    }
}

/// Passwords and sign-ins stay where they belong: in the file you export, the cookies you bring over, the menu
/// that fills a page, and the sheet a site's sign-in asks with.
@MainActor
struct PasswordSafetyTests {
    @Test func exportedFieldsNeverRunAsFormulas() {
        #expect(PasswordExport.field("=HYPERLINK(\"https://evil.example\")") == "\"'=HYPERLINK(\"\"https://evil.example\"\")\"")
        for start in ["+1", "-2", "@SUM(A1)", "\tx"] { #expect(PasswordExport.field(start) == "'" + start) }
        #expect(PasswordExport.field("\rx") == "\"'\rx\"")
        #expect(PasswordExport.field("\r\nx") == "\"'\r\nx\"")
        #expect(PasswordExport.field("sam@example.com") == "sam@example.com")
        #expect(PasswordExport.field("a,b") == "\"a,b\"")
        // The password stays exactly as it is, or the file wouldn't sign you in.
        #expect(PasswordExport.field("=secret", neutralized: false) == "=secret")
    }

    /// Exports are owner-only from the first byte, replace a non-private file, and leave no temp file.
    @Test func anExportIsYoursAloneFromTheStart() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("PasswordExport-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Passwords.csv")
        try Data("old".utf8).write(to: file)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        try PasswordExport.writePrivately(Data("name,url\n".utf8), to: file)
        #expect((try fm.attributesOfItem(atPath: file.path))[.posixPermissions] as? Int == 0o600)
        #expect(try String(contentsOf: file, encoding: .utf8) == "name,url\n")
        #expect(try fm.contentsOfDirectory(atPath: folder.path) == ["Passwords.csv"])
        // Unwritable destination: an error, nothing left behind.
        let nowhere = folder.appendingPathComponent("missing/Passwords.csv")
        #expect(throws: (any Error).self) { try PasswordExport.writePrivately(Data("x".utf8), to: nowhere) }
        #expect(try fm.contentsOfDirectory(atPath: folder.path) == ["Passwords.csv"])
    }

    @Test func importCopiesAreYoursAloneAndLeftoversGo() throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent("PasswordSafetyTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: parent) }
        let old = try ImportScratch.makeFolder("zigzag-safari-", in: parent)
        #expect((try fm.attributesOfItem(atPath: old.path))[.posixPermissions] as? Int == 0o700)
        try fm.setAttributes([.creationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: old.path)
        let fresh = try ImportScratch.makeFolder("zigzag-import-", in: parent)
        let other = parent.appendingPathComponent("someone-else", isDirectory: true)
        try fm.createDirectory(at: other, withIntermediateDirectories: true)
        try fm.setAttributes([.creationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: other.path)

        ImportScratch.removeLeftovers(in: parent)
        #expect(!fm.fileExists(atPath: old.path))
        // One made just now may be another Zigzag's import in progress; folders that aren't Zigzag's stay.
        #expect(fm.fileExists(atPath: fresh.path))
        #expect(fm.fileExists(atPath: other.path))
    }

    // MARK: Pages

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    /// A made-up page on https://example.com, in a window that's never shown.
    private func page(_ html: String, configuration: WKWebViewConfiguration = WKWebViewConfiguration()) async -> (WKWebView, NSWindow, Loading) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        window.contentView = webView
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://example.com/"))
        }
        return (webView, window, loading)
    }

    private func value(_ id: String, in webView: WKWebView) async -> String? {
        try? await webView.evaluateJavaScript("document.getElementById('\(id)').value") as? String
    }

    private func fillMyCard(_ webView: WKWebView, focusing id: String) async throws {
        _ = try await webView.evaluateJavaScript("document.getElementById('\(id)').focus()")
        let values: [String: String] = ["given-name": "Ada", "email": "ada@example.com", "tel": "555 0100"]
        _ = try await webView.callAsyncJavaScript(Autofill.formFiller, arguments: ["values": values, "expectedOrigin": "https://example.com"],
                                                  in: nil, contentWorld: .defaultClient)
    }

    @Test func myCardFillsOnlyWhatsOnScreen() async throws {
        let (webView, _, _) = await page("""
        <form><input id="name" name="first_name"><input id="email" name="email"><div style="height: 1000px"></div><input id="far" name="phone"></form>
        """)
        try await fillMyCard(webView, focusing: "name")
        #expect(await value("name", in: webView) == "Ada")
        #expect(await value("email", in: webView) == "ada@example.com")
        // Below the screen: you'd never see it filled.
        #expect(await value("far", in: webView) == "")
    }

    @Test func myCardFillsOnlyYourPartOfTheForm() async throws {
        let (webView, _, _) = await page("""
        <form><input id="name" autocomplete="shipping given-name"><input id="email" autocomplete="shipping email">
        <input id="billing" autocomplete="billing email"></form>
        """)
        try await fillMyCard(webView, focusing: "name")
        #expect(await value("email", in: webView) == "ada@example.com")
        #expect(await value("billing", in: webView) == "")
    }

    /// The name you go by on a site is yours to type; an email field marked username still gets your email.
    @Test func myCardLeavesUsernamesToYou() async throws {
        let (webView, _, _) = await page("""
        <form><input id="full" placeholder="Full name"><input id="user" name="username"><input id="marked" name="handle_name" autocomplete="username">
        <input id="nick" aria-label="Nickname"><input id="middle" name="middle_name"><input id="mail" name="email" autocomplete="username">
        <input id="user_name" name="user[name]"></form>
        """)
        _ = try await webView.evaluateJavaScript("document.getElementById('full').focus()")
        _ = try await webView.callAsyncJavaScript(Autofill.formFiller, arguments: ["values": ["name": "Ada Lovelace", "email": "ada@example.com"], "expectedOrigin": "https://example.com"],
                                                  in: nil, contentWorld: .defaultClient)
        #expect(await value("full", in: webView) == "Ada Lovelace")
        #expect(await value("mail", in: webView) == "ada@example.com")
        #expect(await value("user_name", in: webView) == "Ada Lovelace")
        for id in ["user", "marked", "nick", "middle"] { #expect(await value(id, in: webView) == "", "\(id)") }
    }

    /// On a sign-up form your own name isn't a field you sign in with, so it offers My Card and gets no key icon.
    @Test func yourNameOnASignUpFormIsntASignInField() async throws {
        let (webView, _, _) = await page("""
        <form><input id="given" autocomplete="given-name"><input id="last" name="user_last_name"><input id="whole" placeholder="Full name">
        <input id="user" name="username"><input id="mail" name="email"><input id="plain" name="name"><input id="both" placeholder="Username or full name">
        <input id="tel" type="tel" name="account_phone"><input id="pass" type="password"></form>
        """)
        let found = try await webView.callAsyncJavaScript("\(Autofill.signInCheck); return [...document.querySelectorAll('input')].filter(signIn).map((e) => e.id);",
                                                          arguments: [:], in: nil, contentWorld: .defaultClient) as? [String]
        #expect(found == ["user", "mail", "plain", "both", "tel", "pass"])
    }

    @Test func yourNameIsInItsLanguagesOrder() {
        #expect(ContactCard.fullName(given: "小明", family: "王") == "王小明")
        #expect(ContactCard.fullName(given: "太郎", family: "山田") == "山田太郎")
        #expect(ContactCard.fullName(given: "さくら", family: "山田") == "山田さくら")
        #expect(ContactCard.fullName(given: "철수", family: "김") == "김철수")
        #expect(ContactCard.fullName(given: "John", family: "Smith") == "John Smith")
        #expect(ContactCard.fullName(given: "Xiaoming", family: "王") == "Xiaoming 王")
        #expect(ContactCard.fullName(given: "Анна", family: "Иванова") == "Анна Иванова")
        #expect(ContactCard.fullName(given: "", family: "王") == "王")
    }

    /// Cards fill only visible fields (no slivers, no faded fields) in the focused form.
    @Test func myCardSkipsFieldsYouWouldntSee() async throws {
        let (webView, _, _) = await page("""
        <form><input id="name" name="first_name"><input id="tiny" name="email" style="width:15px;height:8px;padding:0;border:0">
        <div style="opacity:0.3"><input id="faded" name="phone"></div></form>
        <form><input id="other" name="email"></form>
        """)
        try await fillMyCard(webView, focusing: "name")
        #expect(await value("name", in: webView) == "Ada")
        #expect(await value("tiny", in: webView) == "")
        #expect(await value("faded", in: webView) == "")
        // Another form on the page isn't filled.
        #expect(await value("other", in: webView) == "")
    }

    /// A field outside any form: only that field.
    @Test func myCardWithNoFormFillsOnlyYourField() async throws {
        let (webView, _, _) = await page("""
        <input id="name" name="first_name"><input id="email" name="email"><form><input id="inForm" name="phone"></form>
        """)
        try await fillMyCard(webView, focusing: "name")
        #expect(await value("name", in: webView) == "Ada")
        #expect(await value("email", in: webView) == "")
        #expect(await value("inForm", in: webView) == "")
    }

    /// A field outside any form with card fields around it: that section, not the page.
    @Test func myCardWithNoFormFillsTheFieldsAroundIt() async throws {
        let (webView, _, _) = await page("""
        <section><div><label>First <input id="name" name="first_name"></label></div>
        <div><div><input id="email" name="email"></div></div></section>
        <section><input id="other" name="phone"></section>
        """)
        try await fillMyCard(webView, focusing: "name")
        #expect(await value("name", in: webView) == "Ada")
        #expect(await value("email", in: webView) == "ada@example.com")
        #expect(await value("other", in: webView) == "")
    }

    /// Fields inside an open shadow root, where the focus is only the host element.
    @Test func myCardFillsInsideShadowRoots() async throws {
        let (webView, _, _) = await page("""
        <div id="host"></div>
        <script>document.getElementById('host').attachShadow({ mode: 'open' }).innerHTML =
          '<div><div><input id="name" name="first_name"></div><div><input id="email" name="email"></div></div>';</script>
        """)
        _ = try await webView.evaluateJavaScript("document.getElementById('host').shadowRoot.getElementById('name').focus()")
        let values: [String: String] = ["given-name": "Ada", "email": "ada@example.com"]
        let filled = try await webView.callAsyncJavaScript(Autofill.formFiller, arguments: ["values": values, "expectedOrigin": "https://example.com"],
                                                           in: nil, contentWorld: .defaultClient) as? Int
        #expect(filled == 2)
        let inside = { (id: String) async in
            try? await webView.evaluateJavaScript("document.getElementById('host').shadowRoot.getElementById('\(id)').value") as? String
        }
        #expect(await inside("name") == "Ada")
        #expect(await inside("email") == "ada@example.com")
    }

    /// The page state as the password watcher reads it after a sign-in.
    private func passwordState(_ html: String, scrollTo: Double = 0) async throws -> [String: Any]? {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(PasswordCapture.script)
        let (webView, _, _) = await page(html, configuration: configuration)
        if scrollTo > 0 { _ = try await webView.evaluateJavaScript("window.scrollTo(0, \(scrollTo))") }
        return try await webView.callAsyncJavaScript("return window.__zigzagPasswordState()", arguments: [:], in: nil, contentWorld: .defaultClient) as? [String: Any]
    }

    /// A sign-in form scrolled away or disabled while waiting is still there; removed or moved offscreen means it went through.
    @Test func aFormScrolledAwayOrDisabledHasntGone() async throws {
        let scrolled = try await passwordState("""
        <form><input id="p" type="password" value="typed"></form><div style="height:3000px"></div>
        """, scrollTo: 2000)
        #expect(scrolled?["form"] as? Bool == true)
        #expect(scrolled?["filled"] as? Bool == true)
        let disabled = try await passwordState("<form><input id='p' type='password' value='typed' disabled></form>")
        #expect(disabled?["form"] as? Bool == true)
        let pushedOff = try await passwordState("<form><input id='p' type='password' style='position:absolute;left:-9999px'></form>")
        #expect(pushedOff?["form"] as? Bool == false)
        let removed = try await passwordState("<form><input id='p' type='password' style='display:none'></form>")
        #expect(removed?["form"] as? Bool == false)
    }

    /// What the password watcher tells Zigzag, by kind.
    private final class Heard: NSObject, WKScriptMessageHandler {
        var kinds: [String] = []
        var waiting: (kind: String, done: CheckedContinuation<Void, Never>)?
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let kind = (message.body as? [String: Any])?["kind"] as? String else { return }
            kinds.append(kind)
            if let waiting, waiting.kind == kind { self.waiting = nil; waiting.done.resume() }
        }
        func wait(for kind: String) async {
            if kinds.contains(kind) { return }
            await withCheckedContinuation { waiting = (kind, $0) }
        }
    }

    @Test func aPageCantOfferItsOwnPasswordForSaving() async throws {
        let heard = Heard()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(PasswordCapture.script)
        configuration.userContentController.add(heard, contentWorld: .defaultClient, name: PasswordCapture.messageName)
        let (webView, _, _) = await page("""
        <form action="#"><input id="user" name="username" autocomplete="username"><input id="pass" type="password"><button>Sign in</button></form>
        """, configuration: configuration)
        await heard.wait(for: "page")
        // The page fills in values of its own, says they were typed, and sends the form, all without you.
        _ = try await webView.evaluateJavaScript("""
        user.value = 'sam@example.com'; pass.value = 'page-chosen';
        pass.dispatchEvent(new InputEvent('input', { bubbles: true }));
        document.querySelector('button').click();
        document.querySelector('form').requestSubmit();
        """)
        // Anything the watcher posted arrives before this.
        _ = try await webView.callAsyncJavaScript("window.webkit.messageHandlers.zigzagPassword.postMessage({ kind: 'done' })", arguments: [:],
                                                  in: nil, contentWorld: .defaultClient)
        await heard.wait(for: "done")
        #expect(!heard.kinds.contains("login"))
        #expect(!heard.kinds.contains("change"))
    }

    // MARK: Saved logins

    private func login(_ site: String, _ username: String) -> Credential {
        Credential(id: UUID(), origin: Origin(URL(string: site))!, username: username, title: "", notes: "", otpAuth: "",
                   created: Date(), modified: Date(), lastUsed: nil)
    }

    @Test func signInSheetFillsInOnlyThisAddresssLogin() throws {
        let here = try #require(Origin(URL(string: "https://router.example.com")))
        let exact = login("https://router.example.com", "admin")
        let elsewhere = login("https://mail.example.com", "sam")
        #expect(AuthenticationPrompt.prefill([exact, elsewhere], for: here)?.id == exact.id)
        // Saved for another part of the site only: nothing filled in; it waits behind Saved Passwords.
        #expect(AuthenticationPrompt.prefill([elsewhere], for: here) == nil)
        // Two for this address: you choose.
        #expect(AuthenticationPrompt.prefill([exact, login("https://router.example.com", "guest")], for: here) == nil)
    }

    /// Basic sign-in over plain http says the name and password go unencrypted, as Safari does; over https it doesn't.
    @Test func plainHTTPSignInSaysItsUnencrypted() {
        func space(_ scheme: String) -> URLProtectionSpace {
            URLProtectionSpace(host: "router.example.com", port: scheme == "https" ? 443 : 80, protocol: scheme, realm: "Router",
                               authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        }
        #expect(AuthenticationPrompt.unencryptedLine(space("http")) != nil)
        #expect(AuthenticationPrompt.unencryptedLine(space("https")) == nil)
    }

    @Test func savedSignInsAnswerOnlyTheirOwnSite() {
        // The page's site, other hosts included: answered from saved credentials or the sheet.
        #expect(AuthenticationPrompt.mayAnswer(pageHost: "intranet.example.com", askingHost: "intranet.example.com"))
        #expect(AuthenticationPrompt.mayAnswer(pageHost: "www.example.com", askingHost: "files.example.com"))
        #expect(AuthenticationPrompt.mayAnswer(pageHost: "WWW.Example.com", askingHost: "files.example.com"))
        // A cross-site resource: nothing sent, no prompt.
        #expect(!AuthenticationPrompt.mayAnswer(pageHost: "evil.example", askingHost: "router.example.com"))
        // Different apps on a public suffix are different sites.
        #expect(!AuthenticationPrompt.mayAnswer(pageHost: "evil.vercel.app", askingHost: "myapp.vercel.app"))
        // No page: as before.
        #expect(AuthenticationPrompt.mayAnswer(pageHost: nil, askingHost: "router.example.com"))
        // A page with no site of its own (about:blank, a file): nothing can sign in over it.
        #expect(!AuthenticationPrompt.mayAnswer(pageHost: "", askingHost: "router.example.com"))
    }

    private func logins(_ items: [AutofillMenu.Item]) -> [String] {
        items.map { item in
            switch item {
            case .login(let login): login.username
            case .elsewhere(let logins): "elsewhere: " + logins.map(\.username).joined(separator: ",")
            default: "other"
            }
        }
    }

    @Test func otherPartsOfTheSiteWaitBehindTheirOwnRow() throws {
        let here = try #require(Origin(URL(string: "https://www.example.com")))
        let mine = login("https://www.example.com", "sam"), old = login("http://www.example.com", "old")
        let mail = login("https://mail.example.com", "mail")
        #expect(logins(Autofill.menuItems([mail, mine, old], on: here, systemPasswords: false)) == ["sam", "old", "elsewhere: mail"])
        #expect(logins(Autofill.menuItems([mail], on: here, systemPasswords: false)) == ["elsewhere: mail"])
        #expect(logins(Autofill.menuItems([mine], on: here, systemPasswords: false)) == ["sam"])
    }

    @Test func theMenuTakesNoClickForHalfASecond() async throws {
        let menu = AutofillMenu(items: [.login(login("https://www.example.com", "sam"))], origin: try #require(Origin(URL(string: "https://www.example.com"))))
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        host.addSubview(menu)
        menu.frame = NSRect(x: 0, y: 0, width: 300, height: menu.contentHeight)
        menu.needsLayout = true
        menu.layoutSubtreeIfNeeded()
        // The middle of the first row, in its superview's terms, as hit-testing takes it.
        let onRow = menu.convert(NSPoint(x: 150, y: 28), to: host)
        #expect(menu.hitTest(onRow) === menu)
        try await Task.sleep(for: .milliseconds(600))
        let hit = try #require(menu.hitTest(onRow))
        #expect(hit !== menu)
        #expect(hit is InteractiveView)
    }

    @Test func aPageMovingTheCursorDoesntOpenTheMenu() async throws {
        let heard = Heard()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(Autofill.script)
        configuration.userContentController.add(heard, contentWorld: .defaultClient, name: Autofill.messageName)
        let (webView, _, _) = await page("""
        <form><input id="user" name="username" autocomplete="username" autofocus><input id="pass" type="password"></form>
        <script>setTimeout(() => document.getElementById('pass').focus(), 0)</script>
        """, configuration: configuration)
        #expect(try await webView.evaluateJavaScript("!!window.__zigzagAutofillWatcher", in: nil, contentWorld: .defaultClient) as? Bool == true)
        _ = try await webView.evaluateJavaScript("""
        document.getElementById('user').focus();
        document.getElementById('pass').dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
        document.getElementById('pass').focus();
        """)
        try await Task.sleep(for: .milliseconds(150))
        _ = try await webView.callAsyncJavaScript("window.webkit.messageHandlers.zigzagAutofill.postMessage({ kind: 'done' })", arguments: [:],
                                                  in: nil, contentWorld: .defaultClient)
        await heard.wait(for: "done")
        #expect(!heard.kinds.contains("focus"))
    }
}

/// A site that asks for HTTP sign-in on its first load, where the page has no address of its own yet: a new tab you
/// type into, a link opened in a new tab, a pop-up. The site's own sign-in is still given there.
@MainActor
@Suite(.serialized)
struct FirstLoadSignInTests {
    /// Answers every web view's sign-in as a tab does, noting what the page's address was when asked.
    private final class Delegate: NSObject, WKNavigationDelegate, WKUIDelegate {
        var askedOn: [URL?] = []
        var answers: [URLSession.AuthChallengeDisposition] = []
        var popup: WKWebView?
        func webView(_ webView: WKWebView, respondTo challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodHTTPBasic else { return (.performDefaultHandling, nil) }
            askedOn.append(webView.url)
            let answer = await AuthenticationPrompt.respond(to: challenge, window: nil, store: webView.configuration.websiteDataStore, page: webView)
            answers.append(answer.0)
            return answer
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            let made = WKWebView(frame: .zero, configuration: configuration)
            made.navigationDelegate = self
            popup = made
            return made
        }
    }

    private func page(_ delegate: Delegate) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        return webView
    }

    /// Runs `body` with a server on 127.0.0.1 whose /private asks for Basic sign-in, and a login saved for it.
    private func withSite(_ body: (URL) async throws -> Void) async throws {
        let server = try SignInServer()
        let root = try await server.start()
        defer { server.listener.cancel() }
        let space = URLProtectionSpace(host: "127.0.0.1", port: root.port ?? 0, protocol: NSURLProtectionSpaceHTTP, realm: "Router",
                                       authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        let saved = URLCredential(user: "me", password: "secret", persistence: .forSession)
        URLCredentialStorage.shared.setDefaultCredential(saved, for: space)
        defer { URLCredentialStorage.shared.remove(saved, for: space) }
        try await body(root.appendingPathComponent("private"))
    }

    private func signedIn(_ webView: WKWebView) async throws -> Bool {
        for _ in 0..<100 where webView.title != "signed in" { try await Task.sleep(for: .milliseconds(50)) }
        return webView.title == "signed in"
    }

    /// ⌘T, then an address typed: the new tab's first load asks, and the login saved for the site is given.
    @Test func aNewTabsFirstLoadSignsIn() async throws {
        try await withSite { url in
            let delegate = Delegate()
            let webView = page(delegate)
            #expect(webView.url == nil)
            webView.load(URLRequest(url: url))
            let done = try await signedIn(webView)
            #expect(done)
            #expect(delegate.answers.first == .useCredential)
            #expect(delegate.askedOn.first??.host() == "127.0.0.1")
        }
    }

    /// A link opened in a new tab: a fresh page whose first load is the site that asks.
    @Test func aLinkOpenedInANewTabSignsIn() async throws {
        try await withSite { url in
            let delegate = Delegate()
            let opener = page(delegate)
            opener.loadHTMLString("<a id='a' href='\(url.absoluteString)'>x</a>", baseURL: URL(string: "https://example.com/"))
            for _ in 0..<40 where opener.isLoading || opener.url == nil { try await Task.sleep(for: .milliseconds(50)) }
            let tab = WKWebView(frame: .zero, configuration: opener.configuration)
            tab.navigationDelegate = delegate
            var request = URLRequest(url: url)
            request.setValue("https://example.com/", forHTTPHeaderField: "Referer")
            tab.load(request)
            let done = try await signedIn(tab)
            #expect(done)
            #expect(delegate.answers.first == .useCredential)
        }
    }

    /// A pop-up whose first load is the site that asks.
    @Test func aPopUpsFirstLoadSignsIn() async throws {
        try await withSite { url in
            let delegate = Delegate()
            let opener = page(delegate)
            opener.loadHTMLString("<p id='ready'></p>", baseURL: URL(string: "https://example.com/"))
            for _ in 0..<40 where opener.isLoading || opener.url == nil { try await Task.sleep(for: .milliseconds(50)) }
            _ = try await opener.evaluateJavaScript("window.open('\(url.absoluteString)'); 1")
            for _ in 0..<40 where delegate.popup == nil { try await Task.sleep(for: .milliseconds(50)) }
            let popup = try #require(delegate.popup)
            let done = try await signedIn(popup)
            #expect(done)
            #expect(delegate.answers.first == .useCredential)
        }
    }

    /// A blank page with no load of its own still gets nothing for another site's request.
    @Test func aBlankPageGetsNoSignIn() async throws {
        try await withSite { url in
            let delegate = Delegate()
            let webView = page(delegate)
            webView.loadHTMLString("<img src='\(url.absoluteString)'>", baseURL: nil)
            for _ in 0..<60 where delegate.answers.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            #expect(delegate.answers.allSatisfy { $0 != .useCredential })
        }
    }
}

/// Answers /private with 401 Basic until it's sent a name and password, then a page titled "signed in".
nonisolated final class SignInServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.sign-in")

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let queue = queue
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let signed = request.range(of: "\r\nAuthorization: Basic ", options: .caseInsensitive) != nil
                let body = Data((signed ? "<!doctype html><title>signed in</title>" : "<!doctype html><title>no</title>").utf8)
                let status = signed ? "200 OK" : "401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"Router\""
                let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }
}

struct ServiceTransportTests {
    /// Zigzag's own services, the update feed and its filter lists, are https only; a local service isn't one of them.
    @Test func zigzagsOwnServicesAreHTTPSOnly() throws {
        #expect(ServiceTransport.mayFetch(try #require(URL(string: "https://zigzagbrowser.com/updates/appcast.xml"))))
        #expect(ServiceTransport.mayFetch(try #require(URL(string: "https://ublockorigin.github.io/uAssetsCDN/filters/filters.min.txt"))))
        #expect(!ServiceTransport.mayFetch(try #require(URL(string: "http://zigzagbrowser.com/updates/appcast.xml"))))
        #expect(!ServiceTransport.mayFetch(try #require(URL(string: "http://127.0.0.1:8080/filters.txt"))))
    }
}
