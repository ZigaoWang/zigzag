import Foundation
import Testing
import WebKit
@testable import Zigzag

/// The ways a web app hands over a file it made or asked its server for, each loaded in a real tab and saved to a
/// folder of the test's own (#535). Chrome and Safari save every one of these, under the name the page gave.
@MainActor
@Suite(.serialized)
struct PageDownloadsTests {
    nonisolated private static let docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

    nonisolated private static let page = """
    <!doctype html><title>page</title><body><script>
    const docx = '\(docx)';
    function anchor(href, name) { const a = document.createElement('a'); a.href = href; a.download = name; return a; }
    function wait(ms) { return new Promise(done => setTimeout(done, ms)); }
    const cases = {
      revokedBlob() {
        const url = URL.createObjectURL(new Blob(['revoked'], { type: docx }));
        const a = anchor(url, 'revoked.docx');
        document.body.append(a); a.click(); URL.revokeObjectURL(url); a.remove();
      },
      dataURL() {
        const a = anchor('data:text/csv;base64,' + btoa('data'), 'data.csv');
        document.body.append(a); a.click(); a.remove();
      },
      detachedAnchor() {
        const url = URL.createObjectURL(new Blob(['detached'], { type: 'text/plain' }));
        anchor(url, 'detached.txt').click();
        setTimeout(() => URL.revokeObjectURL(url), 40000);
      },
      openBlob() {
        window.open(URL.createObjectURL(new Blob(['opened'], { type: 'application/octet-stream' })));
      },
      async frameAfterExport(origin) {
        await wait(1500);
        const frame = document.createElement('iframe');
        frame.style = 'width:0;height:0;border:0';
        frame.src = origin + '/attachment/export.docx';
        document.body.append(frame);
      },
      async fetchedBlob() {
        await wait(1500);
        const blob = await (await fetch('/bytes')).blob();
        const url = URL.createObjectURL(blob);
        const a = anchor(url, 'fetched.docx');
        document.body.append(a); a.click(); URL.revokeObjectURL(url);
      },
      formPost() {
        const form = document.createElement('form');
        form.method = 'post'; form.action = '/attachment/posted.docx';
        document.body.append(form); form.submit();
      },
      otherSitesFile(origin) { location.href = origin + '/attachment/other.docx'; },
      sentOnFile(origin) { location.href = origin + '/to?' + location.origin + '/unnamed/said/sent'; },
      async blankWindow() {
        const made = window.open('');
        window.loads = await made.fetch(location.origin + '/ads/one').then(() => true, () => false);
      },
      crossOrigin(origin) {
        const a = anchor(origin + '/plain', 'cross.txt');
        document.body.append(a); a.click();
      },
      attachmentLink(origin) {
        const a = document.createElement('a');
        a.href = origin + '/attachment/linked.docx';
        document.body.append(a); a.click();
      },
      redirectedLink(origin) {
        const a = document.createElement('a');
        a.href = '/to?' + origin + '/attachment/redirected.docx';
        document.body.append(a); a.click();
      },
      newWindowLink() {
        const a = document.createElement('a');
        a.href = '/attachment/window.docx'; a.target = '_blank';
        document.body.append(a); a.click();
      },
      opensWindow() {
        window.open('/attachment/opened.docx');
      },
      newWindowElsewhere(origin) {
        const a = document.createElement('a');
        a.href = origin + '/attachment/elsewhere.docx'; a.target = '_blank';
        document.body.append(a); a.click();
      },
      goesToAttachment(origin) {
        location.href = origin + '/attachment/sent.docx';
      },
    };
    const run = new URLSearchParams(location.search).get('run');
    if (run) addEventListener('load', () => setTimeout(() => cases[run](new URLSearchParams(location.search).get('origin')), 1200));
    </script>
    """

    nonisolated private static func respond(method: String, path: String) -> LocalPageServer.Reply? {
        if let reply = TestLists.sendingOn(path) { return reply }
        if path.hasPrefix("/attachment/") {
            let name = String(path.dropFirst("/attachment/".count))
            return LocalPageServer.Reply(headers: ["Content-Type": docx, "Content-Disposition": "attachment; filename=\"\(name)\""],
                                         body: Data("attachment \(name)".utf8))
        }
        // A file at an address with no name in it: the server names it, or doesn't.
        if path.hasPrefix("/unnamed/said/") {
            return LocalPageServer.Reply(headers: ["Content-Type": "application/pdf", "Content-Disposition": "attachment; filename=\"report.pdf\""],
                                         body: Data("said".utf8))
        }
        if path.hasPrefix("/unnamed/unsaid/") {
            return LocalPageServer.Reply(headers: ["Content-Type": "application/octet-stream"], body: Data("unsaid".utf8))
        }
        if path.hasPrefix("/to?") {
            return LocalPageServer.Reply(status: "302 Found", headers: ["Location": String(path.dropFirst("/to?".count))])
        }
        switch path {
        // A service that takes its time.
        case "/rpc":
            return LocalPageServer.Reply(headers: ["Content-Type": "application/json"], body: Data(#"{"jsonrpc":"2.0","id":"zigzag","result":"ok"}"#.utf8), delay: 1)
        // One that takes its time to say no.
        case "/rpc-refuses":
            return LocalPageServer.Reply(status: "500 Internal Server Error", headers: ["Content-Type": "application/json"], body: Data("{}".utf8), delay: 1)
        case "/bytes": return LocalPageServer.Reply(headers: ["Content-Type": docx], body: Data("fetched".utf8))
        case "/plain": return LocalPageServer.Reply(headers: ["Content-Type": "text/plain"], body: Data("plain".utf8))
        default: return .html(page)
        }
    }

    /// A tab on the test page with its downloads going to a folder of this test's own, never Downloads.
    private final class Setup {
        let server: LocalPageServer
        let site: URL
        /// The same server on another origin.
        let otherSite: URL
        let folder: URL
        let host = WindowlessHost()

        init() async throws {
            server = try LocalPageServer(PageDownloadsTests.respond)
            site = try await server.start()
            otherSite = URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost"))!
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("PageDownloads-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DownloadManager.folder = folder
            DownloadManager.asksWhereToSave = false
        }

        func tab(_ query: String = "") async throws -> Tab {
            let tab = Tab(url: nil, spaceID: UUID())
            tab.host = host
            host.tabs.append(tab)
            let address = URL(string: site.absoluteString + "/page" + query)!
            tab.load(address)
            let page = tab.ensureWebView()
            for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            #expect(page.title == "page")
            return tab
        }

        /// Runs a case as if clicked: WebKit counts a script Zigzag runs as the person's gesture.
        func click(_ name: String, in tab: Tab) async throws {
            _ = try await tab.ensureWebView().callAsyncJavaScript("await cases[name](origin)", arguments: ["name": name, "origin": otherSite.absoluteString],
                                                                  contentWorld: .page)
        }

        /// The file's contents once it's saved, or nil after a while.
        func saved(_ name: String, seconds: Double = 8) async throws -> String? {
            let file = folder.appendingPathComponent(name)
            for _ in 0..<Int(seconds * 20) {
                if let data = try? Data(contentsOf: file), !data.isEmpty { return String(decoding: data, as: UTF8.self) }
                try await Task.sleep(for: .milliseconds(50))
            }
            return nil
        }

        var savedNames: [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        }

        func end() {
            host.tabs.forEach { $0.close() }
            server.stop()
            DownloadManager.folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test func aBlobRevokedRightAfterItsClickSaves() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await setup.click("revokedBlob", in: setup.tab())
        #expect(try await setup.saved("revoked.docx") == "revoked")
    }

    @Test func aDataAddressSavesUnderItsName() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await setup.click("dataURL", in: setup.tab())
        #expect(try await setup.saved("data.csv") == "data")
    }

    @Test func anAnchorNeverAddedToThePageSaves() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await setup.click("detachedAnchor", in: setup.tab())
        #expect(try await setup.saved("detached.txt") == "detached")
    }

    @Test func aBlobOpenedInANewWindowSaves() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await setup.click("openBlob", in: setup.tab())
        for _ in 0..<160 where setup.savedNames.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        let names = setup.savedNames
        #expect(names.count == 1)
        if let name = names.first { #expect(try await setup.saved(name) == "opened") }
    }

    /// Feishu's export: Export is clicked, the file is made on the server, then a hidden frame on another of the
    /// site's origins is pointed at it, long after the click.
    @Test func aHiddenFrameHandingOverAnExportSaves() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await setup.click("frameAfterExport", in: setup.tab())
        #expect(try await setup.saved("export.docx") == "attachment export.docx")
    }

    /// One export with no click at all saves; the next waits for a click or key in the page, which a second export
    /// from the menu has.
    @Test func aHiddenFrameNobodyClickedForSavesOnceThenAfterAClick() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let tab = try await setup.tab("?run=frameAfterExport&origin=\(setup.otherSite.absoluteString)")
        #expect(try await setup.saved("export.docx") == "attachment export.docx")
        try await setup.click("frameAfterExport", in: tab)
        #expect(try await setup.saved("export 2.docx", seconds: 3) == nil)
        PopupNotice.noteInput(in: tab.ensureWebView())
        try await setup.click("frameAfterExport", in: tab)
        #expect(try await setup.saved("export 2.docx") == "attachment export.docx")
    }

    /// Site answers in a suite of the test's own, with Ask before a site downloads files set to `asking`.
    private func withSiteAnswers(asking: Bool, _ body: () async throws -> Void) async throws {
        let suite = "PageDownloadsTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(suite)
        }
        SitePermissions.asksBeforeDownloads = asking
        try await body()
    }

    /// With Ask before a site downloads files on and nobody's answer kept, a hidden frame's export asks, naming the
    /// page's site, instead of saving unasked. With no window to ask in, it isn't saved.
    @Test func aHiddenFrameAsksWhenAskingIsOn() async throws {
        try await withSiteAnswers(asking: true) {
            let setup = try await Setup()
            defer { setup.end() }
            let page = try #require(SiteOrigin.of(setup.site)), frame = try #require(SiteOrigin.of(setup.otherSite))
            try await setup.click("frameAfterExport", in: setup.tab())
            #expect(try await setup.saved("export.docx", seconds: 4) == nil)
            #expect(SitePermissions.hasAsked(.downloads, origin: page, profile: Profile.defaultID))
            #expect(!SitePermissions.hasAsked(.downloads, origin: frame, profile: Profile.defaultID))
            // The page's site allowed: the export saves.
            SitePermissions.remember("allow", subject: PermissionSubject.downloads, origin: page, profile: Profile.defaultID)
            try await setup.click("frameAfterExport", in: setup.tab())
            #expect(try await setup.saved("export.docx") == "attachment export.docx")
        }
    }

    /// A Block kept for the frame's site or for the page's refuses a frame's file, with asking off too.
    @Test func aBlockForTheFramesSiteOrThePagesStopsAFramesFile() async throws {
        for asking in [false, true] {
            try await withSiteAnswers(asking: asking) {
                let setup = try await Setup()
                defer { setup.end() }
                let page = try #require(SiteOrigin.of(setup.site)), frame = try #require(SiteOrigin.of(setup.otherSite))
                SitePermissions.remember("allow", subject: PermissionSubject.downloads, origin: page, profile: Profile.defaultID)
                SitePermissions.remember("deny", subject: PermissionSubject.downloads, origin: frame, profile: Profile.defaultID)
                try await setup.click("frameAfterExport", in: setup.tab())
                #expect(try await setup.saved("export.docx", seconds: 4) == nil, "frame's site blocked, asking \(asking)")
                SitePermissions.remember(nil, subject: PermissionSubject.downloads, origin: frame, profile: Profile.defaultID)
                SitePermissions.remember("deny", subject: PermissionSubject.downloads, origin: page, profile: Profile.defaultID)
                try await setup.click("frameAfterExport", in: setup.tab())
                #expect(try await setup.saved("export.docx", seconds: 4) == nil, "page's site blocked, asking \(asking)")
                #expect(setup.savedNames.isEmpty)
            }
        }
    }

    @Test func aFetchedBlobClickedAfterAnAwaitSaves() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        _ = try await setup.tab("?run=fetchedBlob")
        #expect(try await setup.saved("fetched.docx") == "fetched")
    }

    @Test func aFormPostAnsweredWithAnAttachmentSaves() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await setup.click("formPost", in: setup.tab())
        #expect(try await setup.saved("posted.docx") == "attachment posted.docx")
    }

    /// A page with ad blocking off for its site keeps it off when a file from another site downloads.
    @Test func anotherSitesFileLeavesThePagesOwnBlocking() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await TestLists.using(allowed: ["127.0.0.1"]) {
            let tab = try await setup.tab()
            try await setup.click("otherSitesFile", in: tab)
            #expect(try await setup.saved("other.docx") == "attachment other.docx")
            #expect(try await TestLists.loadsAds(in: tab.ensureWebView()))
        }
    }

    /// A blank window such a page writes into itself goes without the lists too, though the tab had them before.
    @Test func aBlankWindowGoesWithoutTheListsAsItsPageDoes() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await TestLists.using(allowed: ["127.0.0.1"]) {
            let tab = try await setup.tab()
            let page = tab.ensureWebView()
            for site in [setup.otherSite, setup.site] {
                tab.load(site.appending(path: "page"))
                for _ in 0..<100 where page.isLoading || page.url?.host() != site.host() { try await Task.sleep(for: .milliseconds(50)) }
            }
            try await setup.click("blankWindow", in: tab)
            #expect(setup.host.tabs.count == 2)
            #expect(try await page.callAsyncJavaScript("return window.loads", contentWorld: .page) as? Bool == true)
        }
    }

    /// The download attribute only names same-origin files; another origin's link opens, as in Chrome and Safari.
    @Test func anotherOriginsDownloadLinkOpens() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let tab = try await setup.tab()
        try await setup.click("crossOrigin", in: tab)
        let page = tab.ensureWebView()
        // Plain text opens in the text viewer, at the file's own address.
        for _ in 0..<100 where tab.shownURL?.path != "/plain" || page.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        #expect(tab.shownURL?.host() == "localhost")
        #expect(tab.shownURL?.path == "/plain")
        #expect(setup.savedNames.isEmpty)
    }

    /// A rule that takes this test's unnamed files and nothing else, already answered Hand Off; `body` gets what each
    /// handoff carried. The rule runs `/usr/bin/true`, so nothing leaves the test.
    private func handingOffUnnamedFiles(_ type: DownloadRule.HandoffType = .url,
                                        _ body: (Setup, _ handedOff: @escaping () -> [DownloadHandoff.Request]) async throws -> Void) async throws {
        let setup = try await Setup()
        var action = DownloadRuleAction(kind: .runScript)
        action.scriptPath = "/usr/bin/true"
        var rule = DownloadRule(name: "Unnamed \(UUID().uuidString)", applies: .downloads, match: .contains,
                                pattern: "127.0.0.1:\(setup.site.port ?? 0)/unnamed/", action: action, handoffType: type)
        rule.handoffAnswer = "handOff"
        let store = DownloadRulesStore.shared
        store.replace(store.rules + [rule])
        let seen = Handoffs()
        DownloadHandoff.debugPerformed = { if $0.url.port == setup.site.port { seen.requests.append($0) } }
        defer {
            DownloadHandoff.debugPerformed = nil
            store.replace(store.rules.filter { $0.id != rule.id })
            for record in DownloadManager.shared.items where record.sourceURL?.port == setup.site.port { DownloadManager.shared.remove(record) }
            setup.end()
        }
        try await body(setup) { seen.requests }
    }

    /// Waits for one handoff and gives what it carried.
    private func theHandoff(_ handedOff: () -> [DownloadHandoff.Request]) async throws -> DownloadHandoff.Request? {
        for _ in 0..<160 where handedOff().isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        // Time for a second one that shouldn't come.
        try await Task.sleep(for: .milliseconds(500))
        #expect(handedOff().count == 1)
        return handedOff().first
    }

    /// The row a handoff left in the downloads panel.
    private func recordName(for request: DownloadHandoff.Request?) -> String? {
        DownloadManager.shared.items.first { $0.state == .handedOff && $0.sourceURL == request?.url }?.filename
    }

    /// A response naming its file hands off that name as known, though its address has none (#714).
    @Test func aRespondedNameIsHandedOffAsKnown() async throws {
        try await handingOffUnnamedFiles { setup, handedOff in
            let tab = try await setup.tab()
            let address = URL(string: setup.site.absoluteString + "/unnamed/said/368736fb-8b86-480b-a671-043adefc80b0")!
            tab.load(address)
            let request = try await theHandoff(handedOff)
            #expect(request?.url == address)
            #expect(request?.filename == "report.pdf")
            #expect(request?.filenameIsKnown == true)
            #expect(recordName(for: request) == "report.pdf")
            #expect(setup.savedNames.isEmpty)
        }
    }

    /// A clicked file that a site without ad blocking sends the page on to is still the click's, though the page is
    /// loaded again where it's blocked.
    @Test func aFileSentOnIsStillTheClicks() async throws {
        try await handingOffUnnamedFiles { setup, handedOff in
            try await TestLists.using(allowed: ["localhost"]) {
                try await setup.click("sentOnFile", in: setup.tab())
                let request = try await theHandoff(handedOff)
                #expect(request?.url.path == "/unnamed/said/sent")
                #expect(request?.wasClicked == true)
            }
        }
    }

    /// A response that names nothing hands off the address's last part as a guess, and its row still shows it.
    @Test func anUnnamedResponseIsHandedOffAsAGuess() async throws {
        try await handingOffUnnamedFiles { setup, handedOff in
            let tab = try await setup.tab()
            tab.load(URL(string: setup.site.absoluteString + "/unnamed/unsaid/368736fb-8b86-480b-a671-043adefc80b0")!)
            let request = try await theHandoff(handedOff)
            #expect(request?.filename == "368736fb-8b86-480b-a671-043adefc80b0")
            #expect(request?.filenameIsKnown == false)
            #expect(recordName(for: request) == "368736fb-8b86-480b-a671-043adefc80b0")
            #expect(setup.savedNames.isEmpty)
        }
    }

    /// A clicked download link is taken before any response, so its name can only be a guess.
    @Test func aClickedDownloadLinkIsHandedOffAsAGuess() async throws {
        try await handingOffUnnamedFiles { setup, handedOff in
            let tab = try await setup.tab()
            _ = try await tab.ensureWebView().callAsyncJavaScript(
                "const a = anchor('/unnamed/said/Sdd4ff88a49a64c1eb11a8bf1b460ae05A.pdf', ''); document.body.append(a); a.click();",
                contentWorld: .page)
            let request = try await theHandoff(handedOff)
            #expect(request?.filename == "Sdd4ff88a49a64c1eb11a8bf1b460ae05A.pdf")
            #expect(request?.filenameIsKnown == false)
            #expect(recordName(for: request) == "Sdd4ff88a49a64c1eb11a8bf1b460ae05A.pdf")
            #expect(setup.savedNames.isEmpty)
        }
    }

    /// A download the navigation never saw is offered to the rule with WebKit's name for it, which is known.
    @Test func aDownloadStartedDirectlyIsHandedOffUnderWebKitsName() async throws {
        try await handingOffUnnamedFiles { setup, handedOff in
            let tab = try await setup.tab()
            let page = tab.ensureWebView()
            let address = URL(string: setup.site.absoluteString + "/unnamed/said/368736fb-8b86-480b-a671-043adefc80b0")!
            page.startDownload(using: URLRequest(url: address)) { DownloadManager.shared.track($0, window: nil) }
            let request = try await theHandoff(handedOff)
            #expect(request?.filename == "report.pdf")
            #expect(request?.filenameIsKnown == true)
            #expect(recordName(for: request) == "report.pdf")
            #expect(setup.savedNames.isEmpty)
        }
    }

    /// A download the navigation never saw hands off the type the server sent with it, as its URL or as a file.
    @Test func aDownloadStartedDirectlyIsHandedOffWithItsType() async throws {
        for type in [DownloadRule.HandoffType.url, .file] {
            try await handingOffUnnamedFiles(type) { setup, handedOff in
                let page = try await setup.tab().ensureWebView()
                let address = URL(string: setup.site.absoluteString + "/unnamed/said/368736fb-8b86-480b-a671-043adefc80b0")!
                page.startDownload(using: URLRequest(url: address)) { DownloadManager.shared.track($0, window: nil) }
                let request = try await theHandoff(handedOff)
                #expect(request?.mime == "application/pdf", "\(type)")
            }
        }
    }

    /// A File handoff answered at the click, before any response, has the type once the server has sent it.
    @Test func aClickedDownloadLinkHandsOffItsFileWithItsType() async throws {
        try await handingOffUnnamedFiles(.file) { setup, handedOff in
            let tab = try await setup.tab()
            _ = try await tab.ensureWebView().callAsyncJavaScript(
                "const a = anchor('/unnamed/said/report.pdf', ''); document.body.append(a); a.click();", contentWorld: .page)
            let request = try await theHandoff(handedOff)
            #expect(request?.mime == "application/pdf")
            #expect(setup.savedNames == ["report.pdf"])
        }
    }

    /// A rule for this test's `/attachment/` files, already answered Hand Off.
    private func attachmentRule(_ setup: Setup, applies: DownloadRule.Applies = .downloads, script: String = "/usr/bin/true") -> DownloadRule {
        var action = DownloadRuleAction(kind: .runScript)
        action.scriptPath = script
        var rule = DownloadRule(name: "Attachments \(UUID().uuidString)", applies: applies, match: .contains,
                                pattern: ":\(setup.site.port ?? 0)/attachment/", action: action)
        rule.handoffAnswer = "handOff"
        return rule
    }

    /// Puts `rules` on the list while `body` runs, which gets what each handoff to this test's server carried.
    private func with(_ rules: DownloadRule..., in setup: Setup,
                      _ body: (_ handedOff: @escaping () -> [DownloadHandoff.Request]) async throws -> Void) async throws {
        let store = DownloadRulesStore.shared
        store.replace(store.rules + rules)
        let seen = Handoffs()
        DownloadHandoff.debugPerformed = { if $0.url.port == setup.site.port { seen.requests.append($0) } }
        defer {
            DownloadHandoff.debugPerformed = nil
            store.replace(store.rules.filter { !rules.map(\.id).contains($0.id) })
            for record in DownloadManager.shared.items where record.sourceURL?.port == setup.site.port { DownloadManager.shared.remove(record) }
        }
        try await body { seen.requests }
    }

    /// Gives `answer` to every question about this test's files while `body` runs, which gets what each one asked about.
    private func answering(_ answer: DownloadHandoff.Decision, in setup: Setup,
                           _ body: (_ asked: @escaping () -> [DownloadHandoff.Request]) async throws -> Void) async throws {
        let seen = Handoffs()
        DownloadHandoff.debugAnswer = {
            guard $0.url.port == setup.site.port else { return nil }
            seen.requests.append($0)
            return answer
        }
        defer { DownloadHandoff.debugAnswer = nil }
        try await body { seen.requests }
    }

    /// Nobody has a file its rule's app, script or service couldn't be handed, so it's saved, and the rule is tried
    /// once for it.
    @Test func aDownloadThatCouldNotBeHandedOffIsSaved() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await with(attachmentRule(setup, script: "/nonexistent/\(UUID().uuidString)"), in: setup) { handedOff in
            let tab = try await setup.tab()
            tab.load(setup.site.appending(path: "attachment/sent.docx"))
            #expect(try await setup.saved("sent.docx") == "attachment sent.docx")
            #expect(handedOff().count == 1)

            // A download link is offered before there is any response.
            _ = try await setup.tab().ensureWebView().callAsyncJavaScript(
                "const a = anchor('/attachment/clicked.docx', ''); document.body.append(a); a.click();", contentWorld: .page)
            #expect(try await setup.saved("clicked.docx") == "attachment clicked.docx")
            #expect(handedOff().count == 2)

            let popup = PopupWindowController.open(configuration: WebKitSetup.makeConfiguration(for: Profiles.shared.default),
                                                   features: WKWindowFeatures(), parent: nil, opener: nil)
            defer { popup.window?.close() }
            popup.load(URLRequest(url: setup.site.appending(path: "attachment/popup.docx")))
            #expect(try await setup.saved("popup.docx") == "attachment popup.docx")
            #expect(handedOff().count == 3)
        }
    }

    /// A download link clicked again while its service has yet to fail: one copy, and the service isn't tried again. In a
    /// pop-up too.
    @Test func aDownloadClickedTwiceThatCouldNotBeHandedOffIsSavedOnce() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        var rule = attachmentRule(setup)
        rule.action = DownloadRuleAction(kind: .jsonRPC)
        rule.action.rpcEndpoint = setup.site.absoluteString + "/rpc-refuses"
        rule.action.rpcMethod = "add"
        let twice = "for (const n of [1, 2]) { const a = anchor('/attachment/' + name, ''); document.body.append(a); a.click(); await wait(200); }"
        try await with(rule, in: setup) { handedOff in
            _ = try await setup.tab().ensureWebView().callAsyncJavaScript(twice, arguments: ["name": "twice.docx"], contentWorld: .page)
            #expect(try await setup.saved("twice.docx") == "attachment twice.docx")
            try await withPopup(setup) { _, popup in
                _ = try await popup.callAsyncJavaScript(twice, arguments: ["name": "popup.docx"], contentWorld: .page)
                #expect(try await setup.saved("popup.docx") == "attachment popup.docx")
            }
            // Time for a second copy that shouldn't come.
            try await Task.sleep(for: .milliseconds(1500))
            #expect(setup.savedNames == ["popup.docx", "twice.docx"])
            #expect(handedOff().count == 2)
        }
    }

    /// A file on another server is asked about for the page it was asked for on, through its redirects too. A page
    /// that goes there with no click of yours gets none of that server's cookies; an address you typed is its own.
    @Test func aFileOnAnotherServerIsHandedOffForItsPage() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let page = SiteOrigin.of(setup.site), files = SiteOrigin.of(setup.otherSite)
        for name in ["attachmentLink", "redirectedLink"] {
            try await with(attachmentRule(setup), in: setup) { handedOff in
                try await setup.click(name, in: setup.tab())
                let request = try await theHandoff(handedOff)
                #expect(request.map { SiteOrigin.of($0.url) } == files, "\(name)")
                #expect(request?.pageOrigin == page, "\(name)")
                #expect(request.map { DownloadHandoff.maySendCookies($0) } == true, "\(name)")
            }
        }
        try await with(attachmentRule(setup), in: setup) { handedOff in
            _ = try await setup.tab("?run=goesToAttachment&origin=\(setup.otherSite.absoluteString)")
            let request = try await theHandoff(handedOff)
            #expect(request?.pageOrigin == page)
            #expect(request.map { DownloadHandoff.maySendCookies($0) } == false)
        }
        try await with(attachmentRule(setup), in: setup) { handedOff in
            let typed = try #require(URL(string: "\(setup.site.absoluteString)/to?\(setup.otherSite.absoluteString)/attachment/typed.docx"))
            try await setup.tab().load(typed, by: .you)
            let request = try await theHandoff(handedOff)
            #expect(request?.pageOrigin == files)
            #expect(request.map { DownloadHandoff.maySendCookies($0) } == true)
        }
        #expect(setup.savedNames.isEmpty)
    }

    /// The same in a pop-up's page.
    @Test func aPopupsFileOnAnotherServerIsHandedOffForItsPage() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await with(attachmentRule(setup), in: setup) { handedOff in
            try await withPopup(setup) { _, popup in
                _ = try await popup.callAsyncJavaScript("cases.attachmentLink(origin)", arguments: ["origin": setup.otherSite.absoluteString],
                                                        contentWorld: .page)
                #expect(try await theHandoff(handedOff)?.pageOrigin == SiteOrigin.of(setup.site))
            }
        }
    }

    /// Save in Zigzag answered on the page covers a file it gets from another server.
    @Test func thePagesAnswerCoversAFileOnAnotherServer() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let rule = attachmentRule(setup)
        try await with(rule, in: setup) { handedOff in
            let tab = try await setup.tab()
            tab.permissionAnswers.note("browser", key: try #require(SiteOrigin.of(setup.site)), kind: DownloadHandoff.handoffKind(rule))
            try await setup.click("attachmentLink", in: tab)
            #expect(try await setup.saved("linked.docx") == "attachment linked.docx")
            #expect(handedOff().isEmpty)
        }
    }

    /// A link Zigzag opens itself, here a pinned page's to another site, is asked about for the page it was on, as a
    /// click of yours: WebKit says neither of the new tab's load.
    @Test func aLinkOpenedInATabOfItsOwnIsHandedOffForItsPage() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let page = try #require(SiteOrigin.of(setup.site))
        let rule = attachmentRule(setup)
        func pinnedTab() async throws -> Tab {
            let tab = try await setup.tab()
            tab.bookmarkID = UUID()
            return tab
        }
        try await with(rule, in: setup) { handedOff in
            try await setup.click("attachmentLink", in: pinnedTab())
            let request = try await theHandoff(handedOff)
            #expect(setup.host.tabs.count == 2)
            #expect(request?.pageOrigin == page)
            #expect(request.map { DownloadHandoff.maySendCookies($0) } == true)
        }
        // Save in Zigzag kept for the page's site covers it there.
        try await withSiteAnswers(asking: false) {
            SitePermissions.remember("browser", subject: PermissionSubject.handoff(rule.id), origin: page, profile: Profile.defaultID)
            try await with(rule, in: setup) { handedOff in
                try await setup.click("attachmentLink", in: pinnedTab())
                #expect(try await setup.saved("linked.docx") == "attachment linked.docx")
                #expect(handedOff().isEmpty)
            }
        }
    }

    /// A clicked link that opens a new tab, to a file on another server: the click goes with it, from a pop-up too.
    @Test func aNewTabLinksFileIsHandedOffAsClicked() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let page = try #require(SiteOrigin.of(setup.site))
        try await with(attachmentRule(setup), in: setup) { handedOff in
            try await setup.click("newWindowElsewhere", in: setup.tab())
            let request = try await theHandoff(handedOff)
            #expect(setup.host.tabs.count == 2)
            #expect(request?.pageOrigin == page)
            #expect(request.map { DownloadHandoff.maySendCookies($0) } == true)
        }
        try await with(attachmentRule(setup), in: setup) { handedOff in
            try await withPopup(setup) { _, popup in
                _ = try await popup.callAsyncJavaScript("cases.newWindowElsewhere(origin)", arguments: ["origin": setup.otherSite.absoluteString],
                                                        contentWorld: .page)
                let request = try await theHandoff(handedOff)
                #expect(request?.pageOrigin == page)
                #expect(request.map { DownloadHandoff.maySendCookies($0) } == true)
            }
        }
    }

    /// The tab's decline flag can be gone by the time WebKit hands over the download. The link
    /// alone keeps its own rule from asking again, while a different file rule can still take it.
    @Test func aDownloadRemembersWhichRuleAlreadyAskedAboutTheLink() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let rule = attachmentRule(setup)
        try await with(rule, in: setup) { handedOff in
            let page = try await setup.tab().ensureWebView()
            func start(_ name: String, askedRule: UUID) {
                let link = PageLink(site: SiteOrigin.of(setup.site), wasClicked: true, askedRule: askedRule)
                let address = setup.site.appending(path: "attachment/" + name)
                page.startDownload(using: URLRequest(url: address)) {
                    DownloadManager.shared.track($0, window: nil, link: link)
                }
            }
            start("kept.docx", askedRule: rule.id)
            #expect(try await setup.saved("kept.docx") == "attachment kept.docx")
            #expect(handedOff().isEmpty)
            start("other.docx", askedRule: UUID())
            #expect(try await theHandoff(handedOff)?.filename == "other.docx")
        }
    }

    /// A search result's new tab brings the results back first; the rule already asked about the link still isn't asked
    /// about its file.
    @Test func aResultsNewTabKeepsWhatWasAskedAboutItsLink() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let rule = attachmentRule(setup)
        try await with(rule, in: setup) { handedOff in
            let results = try await setup.tab()
            let history = try #require(results.interactionStateForSaving)
            let tab = Tab(url: nil, spaceID: results.spaceID)
            tab.host = setup.host
            setup.host.tabs.append(tab)
            tab.restoreHistory(history, thenLoad: setup.otherSite.appending(path: "attachment/found.docx"),
                               by: .link(PageLink(site: SiteOrigin.of(setup.site), wasClicked: true, askedRule: rule.id)))
            #expect(try await setup.saved("found.docx") == "attachment found.docx")
            #expect(handedOff().isEmpty)
        }
    }

    /// Open in Browser answered for a link that opens a new tab: the file it turns out to be is saved, not offered to
    /// the same rule again. Another rule may still take it.
    @Test func aNewTabLinkLeftInTheBrowserIsNotAskedAboutAgain() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let page = try #require(SiteOrigin.of(setup.site))
        let asked = attachmentRule(setup, applies: .linksAndDownloads)
        try await with(asked, in: setup) { handedOff in
            let tab = try await setup.tab()
            tab.permissionAnswers.note("browser", key: page, kind: DownloadHandoff.handoffKind(asked))
            try await setup.click("newWindowLink", in: tab)
            #expect(try await setup.saved("window.docx") == "attachment window.docx")
            #expect(setup.host.tabs.count == 2)
            #expect(handedOff().isEmpty)
        }
        try await with(attachmentRule(setup), asked, in: setup) { handedOff in
            let tab = try await setup.tab()
            tab.permissionAnswers.note("browser", key: page, kind: DownloadHandoff.handoffKind(asked))
            try await setup.click("newWindowLink", in: tab)
            #expect(try await theHandoff(handedOff)?.filename == "window.docx")
        }
    }

    /// The same for a link Zigzag opens in a tab of its own, here a pinned page's to another site.
    @Test func aPinnedPagesLinkLeftInTheBrowserIsNotAskedAboutAgain() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        var rule = attachmentRule(setup, applies: .linksAndDownloads)
        rule.handoffAnswer = nil
        try await with(rule, in: setup) { handedOff in
            try await answering(.init(gate: .browser), in: setup) { asked in
                let tab = try await setup.tab()
                tab.bookmarkID = UUID()
                try await setup.click("attachmentLink", in: tab)
                #expect(try await setup.saved("linked.docx") == "attachment linked.docx")
                #expect(setup.host.tabs.count == 2)
                #expect(asked().count == 1)
                #expect(handedOff().isEmpty)
            }
        }
    }

    /// A question about a link that opens a new tab, put off: one question a click, and the tab opens. So with where to
    /// open it, asked once Hand Off is chosen.
    @Test func aNewTabLinksQuestionPutOffIsAskedOnce() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        var rule = attachmentRule(setup, applies: .linksAndDownloads)
        rule.handoffAnswer = nil
        try await with(rule, in: setup) { handedOff in
            try await answering(.init(gate: .browser, declined: true), in: setup) { asked in
                let tab = try await setup.tab()
                try await setup.click("newWindowLink", in: tab)
                #expect(try await setup.saved("window.docx") == "attachment window.docx")
                #expect(setup.host.tabs.count == 2)
                #expect(asked().count == 1)
                try await setup.click("newWindowLink", in: tab)
                #expect(try await setup.saved("window 2.docx") == "attachment window.docx")
                #expect(asked().count == 2)
                #expect(handedOff().isEmpty)
            }
        }
        rule = openingRule(setup, in: .ask)
        rule.handoffAnswer = nil
        try await with(rule, in: setup) { handedOff in
            // Nowhere to ask, as when it's put off.
            try await answering(.init(gate: .handOff), in: setup) { asked in
                try await setup.click("newWindowLink", in: setup.tab())
                #expect(try await setup.saved("window 3.docx") == "attachment window.docx")
                #expect(asked().count == 1)
                #expect(handedOff().count == 1)
            }
        }
    }

    /// Clicked again while the service is still taking it, a link that opens a new tab is handed off once, as one that
    /// opens in its own tab is. So is a page's own window.open.
    @Test func aNewTabLinkClickedTwiceIsHandedOffOnce() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        var rule = attachmentRule(setup, applies: .linksAndDownloads)
        rule.action = DownloadRuleAction(kind: .jsonRPC)
        rule.action.rpcEndpoint = setup.site.absoluteString + "/rpc"
        rule.action.rpcMethod = "add"
        for (name, file) in [("newWindowLink", "window.docx"), ("opensWindow", "opened.docx")] {
            try await with(rule, in: setup) { handedOff in
                let tab = try await setup.tab()
                let tabs = setup.host.tabs.count
                try await setup.click(name, in: tab)
                try await setup.click(name, in: tab)
                let request = try await theHandoff(handedOff)
                for _ in 0..<100 where recordName(for: request) == nil { try await Task.sleep(for: .milliseconds(50)) }
                #expect(recordName(for: request) == file, "\(name)")
                #expect(handedOff().count == 1, "\(name)")
                #expect(setup.host.tabs.count == tabs, "\(name)")
                // Taken: a click hands it off again.
                try await setup.click(name, in: tab)
                for _ in 0..<100 where handedOff().count < 2 { try await Task.sleep(for: .milliseconds(50)) }
                #expect(handedOff().count == 2, "\(name)")
            }
        }
    }

    /// A rule that opens this test's page for its `/attachment/` links, already answered Hand Off.
    private func openingRule(_ setup: Setup, in place: OpenInZigzag.Choice) -> DownloadRule {
        var rule = attachmentRule(setup, applies: .linksAndDownloads)
        rule.action = DownloadRuleAction(kind: .openURL)
        rule.action.urlTemplate = setup.site.absoluteString + "/page?opened"
        rule.action.openIn = place
        return rule
    }

    /// A browser window, never in front, and a pop-up of it on the test page.
    private func withPopup(_ setup: Setup, _ body: (BrowserWindowController, WKWebView) async throws -> Void) async throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        WindowManager.shared.debugController = controller
        defer {
            WindowManager.shared.debugController = nil
            controller.window?.close()
        }
        let popup = PopupWindowController.open(configuration: WebKitSetup.makeConfiguration(for: Profiles.shared.default),
                                               features: WKWindowFeatures(), parent: controller.window, opener: nil)
        defer { popup.window?.close() }
        popup.load(URLRequest(url: setup.site.appending(path: "page")))
        for _ in 0..<100 where popup.isLoading || popup.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        try await body(controller, popup)
    }

    /// An Open URL rule set to Zigzag Mini opens it for a pop-up's link, though a pop-up has no tab, on the pop-up's
    /// own data.
    @Test func aPopupsLinkOpensInZigzagMini() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await with(openingRule(setup, in: .mini), in: setup) { handedOff in
            try await withPopup(setup) { _, popup in
                let open = PopupWindowController.all
                _ = try await popup.callAsyncJavaScript("cases.attachmentLink(origin)", arguments: ["origin": setup.site.absoluteString],
                                                        contentWorld: .page)
                #expect(try await theHandoff(handedOff)?.url.path == "/attachment/linked.docx")
                let mini = try #require(PopupWindowController.all.first { !open.contains($0) })
                defer { mini.window?.close() }
                for _ in 0..<100 where mini.webView.url?.query() != "opened" { try await Task.sleep(for: .milliseconds(50)) }
                #expect(mini.webView.url?.query() == "opened")
                #expect(mini.webView.configuration.websiteDataStore === popup.configuration.websiteDataStore)
                #expect(popup.url?.path == "/page")
            }
        }
    }

    /// The same rule, still asking where to open: a pop-up never asks, so its file is saved in Zigzag, with no question
    /// left over the window behind it.
    @Test func aPopupsFileIsSavedWhenItsRuleStillAsksWhere() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await with(openingRule(setup, in: .ask), in: setup) { handedOff in
            try await withPopup(setup) { controller, popup in
                _ = try await popup.callAsyncJavaScript("cases.attachmentLink(origin)", arguments: ["origin": setup.site.absoluteString],
                                                        contentWorld: .page)
                #expect(try await setup.saved("linked.docx") == "attachment linked.docx")
                #expect(handedOff().isEmpty)
                #expect(!PermissionPrompt.isShowing(in: controller))
            }
        }
    }

    /// The same rule for a link with no page at all, a magnet link kept in the sidebar.
    @Test func aLinkWithNoPageOpensInZigzagMini() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        try await withPopup(setup) { controller, _ in
            let open = MiniWindowController.all
            let request = DownloadHandoff.Request(url: try #require(URL(string: "magnet:?xt=urn:btih:0123456789abcdef&dn=Show")),
                                                  window: controller.window, wasClicked: true)
            #expect(await DownloadHandoff.perform(openingRule(setup, in: .mini), request: request) == .handedOff)
            let mini = try #require(MiniWindowController.all.first { !open.contains($0) })
            defer { mini.window?.close() }
            #expect(mini.tab.url?.query() == "opened")
            #expect(mini.tab.spaceID == controller.tabManager.currentSpaceID)
        }
    }
}

/// What the handoffs of one test carried.
@MainActor private final class Handoffs {
    var requests: [DownloadHandoff.Request] = []
}

/// A browser window with no window: a page's new window becomes a tab of its own, as a click would make one.
@MainActor
final class WindowlessHost: TabHost {
    var tabs: [Tab] = []
    var hostWindow: NSWindow? { nil }
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) {
        let made = Tab(url: url, spaceID: tab.spaceID)
        made.firstLoad.sender = sender
        made.host = self
        tabs.append(made)
        made.ensureWebView()
    }
    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
             features: WKWindowFeatures) -> WKWebView? {
        let made = Tab(url: nil, spaceID: tab.spaceID, configuration: configuration)
        made.host = self
        tabs.append(made)
        return made.ensureWebView()
    }
    func tabDidRequestClose(_ tab: Tab) {}
    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tab(_ tab: Tab, hoveringLink url: URL?) {}
    func tabWantsToBeShown(_ tab: Tab) {}
}
