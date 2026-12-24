import Foundation
import os
import Testing
import WebKit
@testable import Zigzag

/// The ad and tracker lists in the app (scripts/update_blocklists.sh): what they stop, and that pages themselves open.
@MainActor
struct ContentBlockerTests {
    private typealias Rule = [String: [String: Any]]

    private static func rules(_ list: ContentBlocker.Bundled) throws -> [Rule] {
        let json = try #require(list.rules())
        return try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [Rule])
    }

    private static func kind(_ rule: Rule) -> String? { rule["action"]?["type"] as? String }
    private static func types(_ rule: Rule) -> [String]? { rule["trigger"]?["resource-type"] as? [String] }
    private static func context(_ rule: Rule) -> [String]? { rule["trigger"]?["load-context"] as? [String] }
    /// The exception every page opens by.
    private static func opensPages(_ rule: Rule) -> Bool {
        kind(rule) == "ignore-previous-rules" && rule["trigger"]?["url-filter"] as? String == ".*"
            && types(rule) == ["document"] && context(rule) == ["top-frame"]
    }

    @Test func onlyRulesMeantForPagesStopAPage() throws {
        let rules = try Self.rules(.blocking)
        let opening = try #require(rules.firstIndex(where: Self.opensPages))
        #expect(opening > 100_000)
        let stopping = rules[(opening + 1)...].filter {
            Self.kind($0) == "block" && Self.context($0) != ["child-frame"] && Self.types($0)?.contains("document") != false
        }
        #expect(!stopping.isEmpty)
        #expect(stopping.allSatisfy { Self.types($0) == ["document"] })
    }

    /// The exception that opens pages would cancel the hiding rules too, were they in its list.
    @Test func hidingRulesHaveAListOfTheirOwnWithTheSameExceptions() throws {
        let blocking = try Self.rules(.blocking), hiding = try Self.rules(.hiding)
        #expect(!blocking.contains { Self.kind($0) == "css-display-none" })
        #expect(hiding.contains { Self.kind($0) == "css-display-none" })
        #expect(!hiding.contains { Self.kind($0) == "block" || Self.opensPages($0) })
        let exceptions = blocking.filter { Self.kind($0) == "ignore-previous-rules" && !Self.opensPages($0) }
        #expect(exceptions.count > 1_000)
        #expect(Array(hiding.suffix(exceptions.count)) as NSArray == exceptions as NSArray)
    }

    /// A newsletter's link: its click tracker sends you on to the article, and the article's own requests to the
    /// tracker stay blocked.
    @Test func aLinkThroughAClickTrackerOpensThePage() async throws {
        let asked = OSAllocatedUnfairLock<[String]>(initialState: [])
        let server = try LocalPageServer { _, path in
            asked.withLock { $0.append(path) }
            switch path {
            case "/track/click": return .init(status: "302 Found", headers: ["Location": "/article"])
            case "/article":
                return .html("""
                <!doctype html><div class="ad">Ad</div><img src="/track/open.gif"><iframe src="/track/frame"></iframe><img src="/photo.gif">
                """)
            default: return .html("")
            }
        }
        let address = try await server.start()
        defer { server.stop() }

        let opening = try #require(try Self.rules(.blocking).first(where: Self.opensPages))
        let tracker: Rule = ["trigger": ["url-filter": "/track/"], "action": ["type": "block"]]
        let popUp: Rule = ["trigger": ["url-filter": "/popup/", "resource-type": ["document"]], "action": ["type": "block"]]
        let ad: Rule = ["trigger": ["url-filter": ".*"], "action": ["type": "css-display-none", "selector": ".ad"]]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ContentBlockerTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try #require(WKContentRuleListStore(url: folder))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        for (name, rules) in [("blocking", [tracker, opening, popUp]), ("hiding", [ad])] {
            let json = String(decoding: try JSONSerialization.data(withJSONObject: rules), as: UTF8.self)
            configuration.userContentController.add(try #require(try await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: json)))
        }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)

        #expect(await Loading.load(address.appending(path: "track/click"), in: webView) == nil)
        #expect(webView.url?.path() == "/article")
        #expect(asked.withLock { $0.contains("/photo.gif") && !$0.contains("/track/open.gif") && !$0.contains("/track/frame") })
        #expect(try await webView.evaluateJavaScript("getComputedStyle(document.querySelector('.ad')).display") as? String == "none")
        // A rule meant for pages still stops one.
        let stopped = await Loading.load(address.appending(path: "popup/ad"), in: webView)
        #expect(stopped?.domain == "WebKitErrorDomain" && stopped?.code == 104)
    }

    /// The lists reach people only with a release, so scripts/release.sh warns when they're over two weeks old.
    @Test func aReleaseHearsOfOldLists() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("ContentBlockerTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: copy) }
        let scripts = copy.appending(path: "scripts"), lists = copy.appending(path: "Zigzag/Resources/Blocklists")
        for folder in [scripts, lists] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let script = scripts.appending(path: "update_blocklists.sh")
        try FileManager.default.copyItem(at: repo.appending(path: "scripts/update_blocklists.sh"), to: script)

        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = .gmt
        format.dateFormat = "yyyyMMddHHmm"
        func passes(daysOld: Double) throws -> Bool {
            let made = format.string(from: Date(timeIntervalSinceNow: -daysOld * 86_400))
            try Data(#"{"easylist": "\#(made)"}"#.utf8).write(to: lists.appending(path: "blocklist.info.json"))
            let check = Process()
            check.executableURL = URL(fileURLWithPath: "/bin/zsh")
            check.arguments = [script.path, "--check"]
            check.standardOutput = FileHandle.nullDevice
            try check.run()
            check.waitUntilExit()
            return check.terminationStatus == 0
        }
        #expect(try passes(daysOld: 1))
        #expect(try passes(daysOld: 13))
        #expect(try !passes(daysOld: 16))
    }

    private final class Loading: NSObject, WKNavigationDelegate {
        private var done: CheckedContinuation<NSError?, Never>?

        /// Loads a page to its end; the error if it didn't come.
        static func load(_ url: URL, in webView: WKWebView) async -> NSError? {
            let loading = Loading()
            webView.navigationDelegate = loading
            let error = await withCheckedContinuation { done in
                loading.done = done
                webView.load(URLRequest(url: url))
            }
            withExtendedLifetime(loading) {}
            return error
        }

        private func finish(_ error: NSError?) { done?.resume(returning: error); done = nil }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error as NSError) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(error as NSError) }
    }
}
