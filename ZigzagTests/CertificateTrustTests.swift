import Foundation
import os
import Testing
import WebKit
@testable import Zigzag

/// A certificate let through on the warning page: bound to itself, for a while, never without one or for an HSTS site, and said to be not secure.
@MainActor
@Suite(.serialized)
struct CertificateTrustTests {
    @Test func anExceptionIsForItsCertificateOnly() {
        let store = WKWebsiteDataStore.nonPersistent()
        let leaf = Data([1, 2, 3, 4]), other = Data([9, 9, 9])
        // Never without a certificate: empty data would stand for any.
        #expect(!CertificateExceptions.allow("router.local", certificate: nil, in: store))
        #expect(!CertificateExceptions.allow("router.local", certificate: Data(), in: store))
        #expect(!CertificateExceptions.allows("router.local", leaf: other, in: store))
        #expect(!CertificateExceptions.hasException(for: "router.local", in: store))
        #expect(CertificateExceptions.allow("Router.Local", certificate: leaf, in: store))
        #expect(CertificateExceptions.allows("router.local", leaf: leaf, in: store))
        #expect(!CertificateExceptions.allows("router.local", port: 8443, leaf: leaf, in: store))
        #expect(!CertificateExceptions.allows("router.local", leaf: other, in: store))
        #expect(!CertificateExceptions.allows("router.local", leaf: nil, in: store))
        #expect(!CertificateExceptions.allows("router.local", leaf: Data(), in: store))
        #expect(!CertificateExceptions.allows("other.local", leaf: leaf, in: store))
        // Another store (a private window) has its own.
        #expect(!CertificateExceptions.allows("router.local", leaf: leaf, in: WKWebsiteDataStore.nonPersistent()))
    }

    @Test func anExceptionRunsOut() {
        let store = WKWebsiteDataStore.nonPersistent()
        let leaf = Data([7, 7, 7])
        let then = Date(timeIntervalSinceNow: -CertificateExceptions.lifetime - 1)
        CertificateExceptions.allow("nas.local", certificate: leaf, in: store, now: then)
        #expect(!CertificateExceptions.hasException(for: "nas.local", in: store))
        #expect(!CertificateExceptions.allows("nas.local", leaf: leaf, in: store))
        CertificateExceptions.allow("nas.local", certificate: leaf, in: store)
        #expect(CertificateExceptions.allows("nas.local", leaf: leaf, in: store))
        #expect(!CertificateExceptions.allows("nas.local", leaf: leaf, in: store, now: Date(timeIntervalSinceNow: CertificateExceptions.lifetime + 1)))
    }

    /// Reading a certificate asks the system's trust service, which froze Zigzag for a second at a time (#687).
    @Test func aCertificateIsReadOnlyForAHostWithAChoice() {
        let store = WKWebsiteDataStore.nonPersistent()
        let leaf = Data([3, 1, 4])
        var reads = 0
        func read() -> Data? { reads += 1; return leaf }
        // Outside #expect, which works out every argument to show it.
        let allowed = CertificateExceptions.allows("www.youtube.com", leaf: read(), in: store)
        let trusted = CertificateExceptions.wasTrusted("www.youtube.com", leaf: read(), in: store)
        let local = CertificateExceptions.allowsLocalServer("www.youtube.com", port: 443, leaf: read(), askedBy: nil, in: store)
        #expect(!allowed && !trusted && !local)
        #expect(reads == 0)
        CertificateExceptions.allow("router.local", certificate: leaf, in: store)
        let chosen = CertificateExceptions.allows("router.local", leaf: read(), in: store)
        let wasChosen = CertificateExceptions.wasTrusted("router.local", leaf: read(), in: store)
        #expect(chosen && wasChosen)
        #expect(reads == 2)
    }

    @Test func noWayPastWithoutACertificateOrForHSTS() {
        #expect(CertificateExceptions.mayOffer(certificate: Data([1]), strictTransport: false))
        #expect(!CertificateExceptions.mayOffer(certificate: nil, strictTransport: false))
        #expect(!CertificateExceptions.mayOffer(certificate: Data(), strictTransport: false))
        #expect(!CertificateExceptions.mayOffer(certificate: Data([1]), strictTransport: true))
        let url = URL(string: "https://bank.example/")!
        let failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted)
        let page = ErrorPage.html(error: failure, url: url, canGoBack: false, proceedLink: nil, noWayPast: .strictTransport, style: "", nonce: "n")
        #expect(!page.contains(#"class="anyway""#) && !page.contains(CertificateExceptions.scheme))
        #expect(page.contains(ErrorPage.escape(ErrorPage.NoWayPast.strictTransport.text)))
        let unread = ErrorPage.html(error: failure, url: url, canGoBack: false, proceedLink: nil, noWayPast: .noCertificate, style: "", nonce: "n")
        #expect(unread.contains(ErrorPage.escape(ErrorPage.NoWayPast.noCertificate.text)))
    }

    /// A plus, an ampersand or an equals sign written as %2B, %26 or %3D stays so: a share link's token opens as given.
    @Test func certificateProceedKeepsTheAddressAsWritten() throws {
        for address in ["https://nas.local:5001/share?token=ab%2Bcd%3D%3D&mail=me%2Bwork@example.com", "https://nas.local/?q=a+b%26c&d&e=#part+%2B"] {
            let page = try #require(URL(string: address))
            let link = try #require(CertificateExceptions.proceedLink(for: page, nonce: "abc"))
            #expect(CertificateExceptions.destination(of: link, warnedHost: "nas.local", nonce: "abc")?.absoluteString == address)
        }
    }

    @Test func readsStrictTransportHeaders() {
        #expect(StrictTransport.parse("max-age=31536000; includeSubDomains") == .init(maxAge: 31_536_000, includesSubdomains: true))
        #expect(StrictTransport.parse("max-age=\"600\"") == .init(maxAge: 600, includesSubdomains: false))
        #expect(StrictTransport.parse(" includeSubDomains ; max-age=0 ; preload") == .init(maxAge: 0, includesSubdomains: true))
        #expect(StrictTransport.parse("max-age=99999999999999999999999")?.maxAge == 2 * 365 * 24 * 60 * 60)
        for bad in ["", "includeSubDomains", "max-age=", "max-age=-1", "max-age=1e9", "max-age=10; max-age=20", "max-age=+5"] {
            #expect(StrictTransport.parse(bad) == nil, "\(bad)")
        }
    }

    @Test func knowsHSTSHosts() {
        let store = WKWebsiteDataStore.nonPersistent()
        // Whole top-level domains are HSTS in every browser.
        #expect(StrictTransport.isKnown("my.app", in: store))
        #expect(StrictTransport.isKnown("deep.sub.example.dev", in: nil))
        #expect(!StrictTransport.isKnown("router.local", in: store))
        #expect(!StrictTransport.isKnown("192.168.1.1", in: store))
        StrictTransport.note("example.com", policy: .init(maxAge: 600, includesSubdomains: false), in: store)
        #expect(StrictTransport.isKnown("EXAMPLE.com", in: store))
        #expect(!StrictTransport.isKnown("www.example.com", in: store))
        StrictTransport.note("example.org", policy: .init(maxAge: 600, includesSubdomains: true), in: store)
        #expect(StrictTransport.isKnown("a.b.example.org", in: store))
        #expect(!StrictTransport.isKnown("example.org", in: WKWebsiteDataStore.nonPersistent()))
        #expect(!StrictTransport.isKnown("example.org", in: store, now: Date(timeIntervalSinceNow: 601)))
        // max-age=0 takes it back.
        StrictTransport.note("example.com", policy: .init(maxAge: 0, includesSubdomains: false), in: store)
        #expect(!StrictTransport.isKnown("example.com", in: store))
    }

    @Test func strictTransportComesOnlyOverATrustedConnection() throws {
        let store = WKWebsiteDataStore.nonPersistent()
        func response(_ url: String) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: URL(string: url)!, statusCode: 200, httpVersion: "HTTP/1.1",
                                         headerFields: ["Strict-Transport-Security": "max-age=600"]))
        }
        StrictTransport.note(try response("http://plain.example/"), in: store)
        #expect(!StrictTransport.isKnown("plain.example", in: store))
        // Sent over a certificate let through on the warning: ignored, as RFC 6797 says.
        CertificateExceptions.allow("let-through.example", certificate: Data([1]), in: store)
        StrictTransport.note(try response("https://let-through.example/"), in: store)
        #expect(!StrictTransport.isKnown("let-through.example", in: store))
        StrictTransport.note(try response("https://secure.example/"), in: store)
        #expect(StrictTransport.isKnown("secure.example", in: store))
    }

    /// `StrictTransport.listed` does a byte search: the list must be byte-sorted, one per line, no CR (see .gitattributes).
    @Test func thePreloadListIsSortedByteByByte() throws {
        let url = try #require(Bundle.main.url(forResource: "hsts_preload", withExtension: "txt"))
        let data = try Data(contentsOf: url)
        #expect(!data.contains(0x0D))
        #expect(data.last == 0x0A)
        let lines = data.split(separator: 0x0A, omittingEmptySubsequences: false).dropLast()
        #expect(lines.count > 1_000)
        #expect(!lines.contains { $0.isEmpty })
        let unsorted = zip(lines, lines.dropFirst()).first { !$0.lexicographicallyPrecedes($1) }
        #expect(unsorted == nil, "\(unsorted.map { String(decoding: $0.0, as: UTF8.self) + " ≥ " + String(decoding: $0.1, as: UTF8.self) } ?? "")")
    }

    @Test func knowsThePreloadList() {
        #expect(StrictTransport.isPreloadLoaded)
        // Every line is found, nothing in between.
        let list = Data("=alone.example\nb.example\ncovers.example\nz.example\n".utf8)
        for line in ["=alone.example", "b.example", "covers.example", "z.example"] { #expect(StrictTransport.listed(line, in: list)) }
        for line in ["a.example", "alone.example", "c.example", "covers.exampl", "covers.examplex", "zz.example", "=b.example", ""] {
            #expect(!StrictTransport.listed(line, in: list))
        }
        #expect(StrictTransport.isPreloaded("www.google.com") || StrictTransport.isPreloaded("accounts.google.com"))
        #expect(!StrictTransport.isPreloaded("not-a-real-site-zigzag.example"))
        // One name includes subdomains, one doesn't.
        #expect(StrictTransport.isKnown("github.com", in: nil))
        #expect(StrictTransport.isKnown("gist.github.com", in: nil))
        #expect(StrictTransport.isKnown("paypal.com", in: nil))
        #expect(StrictTransport.isKnown("PayPal.com.", in: nil))
        #expect(!StrictTransport.isKnown("not-on-the-list.paypal.com", in: nil))
        #expect(!StrictTransport.isKnown("zigzag-not-preloaded.example", in: nil))
        #expect(!StrictTransport.isKnown("github.com.evil.example", in: nil))
    }

    @Test func aProfileKeepsItsHSTSHostsAcrossLaunches() throws {
        let store = WKWebsiteDataStore.default()
        StrictTransport.forget(in: store)
        StrictTransport.note("kept.example", policy: .init(maxAge: 600, includesSubdomains: true), in: store)
        StrictTransport.note("gone.example", policy: .init(maxAge: 600, includesSubdomains: false), in: store, now: Date(timeIntervalSinceNow: -700))
        StrictTransport.settle()
        // Reloaded as on next launch.
        StrictTransport.reload()
        #expect(StrictTransport.isKnown("www.kept.example", in: store))
        #expect(!StrictTransport.isKnown("gone.example", in: store))
        // Private windows never write.
        let privateStore = WKWebsiteDataStore.nonPersistent()
        StrictTransport.note("private.example", policy: .init(maxAge: 600, includesSubdomains: false), in: privateStore)
        StrictTransport.settle()
        #expect(StrictTransport.isKnown("private.example", in: privateStore))
        #expect(!StrictTransport.isKnown("private.example", in: store))
        // Clearing site data removes it on disk too.
        WebsiteData.forgetConnections(in: store, site: "kept.example")
        StrictTransport.settle()
        StrictTransport.reload()
        #expect(!StrictTransport.isKnown("kept.example", in: store))
        let file = try #require(StrictTransport.file("default"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    /// Many HSTS headers on one page coalesce into one delayed write.
    @Test func manyHSTSHeadersMakeOneWrite() throws {
        let store = WKWebsiteDataStore.default()
        StrictTransport.forget(in: store)
        StrictTransport.settle()
        let file = try #require(StrictTransport.file("default"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        for index in 0..<20 {
            StrictTransport.note("frame\(index).example", policy: .init(maxAge: 600, includesSubdomains: false), in: store)
        }
        // Known immediately, written after the delay (or on quit).
        #expect(StrictTransport.isKnown("frame7.example", in: store))
        StrictTransport.disk.sync {}
        #expect(!FileManager.default.fileExists(atPath: file.path))
        StrictTransport.settle()
        #expect(FileManager.default.fileExists(atPath: file.path))
        StrictTransport.reload()
        #expect(StrictTransport.isKnown("frame19.example", in: store))
        StrictTransport.forget(in: store)
        StrictTransport.settle()
    }

    @Test func clearingSiteDataForgetsExceptions() {
        let store = WKWebsiteDataStore.nonPersistent()
        CertificateExceptions.allow("nas.example.com", certificate: Data([1]), in: store)
        CertificateExceptions.allow("router.local", certificate: Data([2]), in: store)
        StrictTransport.note("example.com", policy: .init(maxAge: 600, includesSubdomains: false), in: store)
        WebsiteData.forgetConnections(in: store, site: "example.com")
        #expect(!CertificateExceptions.hasException(for: "nas.example.com", in: store))
        #expect(CertificateExceptions.hasException(for: "router.local", in: store))
        #expect(!StrictTransport.isKnown("example.com", in: store))
        WebsiteData.forgetConnections(in: store)
        #expect(!CertificateExceptions.hasException(for: "router.local", in: store))
    }

    @Test func aPageOnAnExceptionStaysNotSecureWhenItRunsOut() {
        let store = WKWebsiteDataStore.nonPersistent()
        let leaf = Data([5, 5, 5])
        CertificateExceptions.allow("nas.local", certificate: leaf, in: store, now: Date(timeIntervalSinceNow: -CertificateExceptions.lifetime - 1))
        // New loads are refused, but an already loaded page stays marked.
        #expect(!CertificateExceptions.allows("nas.local", leaf: leaf, in: store))
        #expect(CertificateExceptions.wasTrusted("NAS.local", leaf: leaf, in: store))
        #expect(!CertificateExceptions.wasTrusted("nas.local", leaf: Data([6]), in: store))
        CertificateExceptions.forget(in: store)
        #expect(!CertificateExceptions.wasTrusted("nas.local", leaf: leaf, in: store))
    }

    @Test func siteControlsSayALetThroughCertificateIsNotSecure() {
        let excepted = SitePanel.connection(scheme: "https", onlySecureContent: true, certificateException: true)
        #expect(excepted.value == SitePanel.notSecure && excepted.warns && excepted.reason != nil)
        let secure = SitePanel.connection(scheme: "https", onlySecureContent: true, certificateException: false)
        #expect(secure.value != SitePanel.notSecure && !secure.warns && secure.reason == nil)
        #expect(secure.value == "Secure connection")
        #expect(SitePanel.connection(scheme: "https", onlySecureContent: false, certificateException: false).warns)
        // Zigzag's own warning page in place of the site: no certificate, never secure.
        let warning = SitePanel.connection(scheme: "https", onlySecureContent: true, certificateException: false, hasCertificate: false)
        #expect(warning.value == SitePanel.notSecure && warning.warns)
        let plain = SitePanel.connection(scheme: "http", onlySecureContent: false, certificateException: false)
        #expect(plain.value == SitePanel.notSecure && plain.reason == nil)
    }

    /// A page with no certificate from WebKit (a service worker's): the panel asks the site, once per origin.
    @Test func siteControlsAskTheSiteForACertificateWebKitDidntReport() async throws {
        let data = try #require(Data(base64Encoded: CertificateProblemTests.routerCertificate))
        let certificate = try #require(SecCertificateCreateWithData(nil, data as CFData))
        var made: SecTrust?
        SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, "router.example" as CFString), &made)
        nonisolated(unsafe) let trust = try #require(made)
        let asked = OSAllocatedUnfairLock<[URL]>(initialState: [])
        let fetch = SitePanel.fetchCertificate
        defer { SitePanel.fetchCertificate = fetch }
        SitePanel.fetchCertificate = { origin, _ in
            asked.withLock { $0.append(origin) }
            return CertificateDetails.from(trust)
        }
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "Router", spaceID: Library.shared.spaces[0].id)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://router.example/forum")))
        #expect(tab.webView?.serverTrust == nil)
        let panel = try #require(SitePanel.forTesting(tab: tab))
        defer { panel.close() }
        #expect((panel.debugState["connection"] as? String)?.hasSuffix(" >") == true)
        func trustLine() -> String { ((panel.debugState["certificate"] as? [String: Any])?["trust"] as? String) ?? "" }
        func chain() -> [String] { ((panel.debugState["certificate"] as? [String: Any])?["chain"] as? [String]) ?? [] }
        func settle() async { for _ in 0..<100 where trustLine() == "Checking…" || trustLine().isEmpty { try? await Task.sleep(for: .milliseconds(20)) } }
        panel.debugPage("connection")
        #expect(panel.debugState["page"] as? String == "connection")
        await settle()
        #expect(chain().first?.hasPrefix("router.example") == true)
        #expect(trustLine() == "Certificate isn’t trusted")
        panel.debugPage("main")
        panel.debugPage("connection")
        await settle()
        #expect(chain().first?.hasPrefix("router.example") == true)
        #expect(asked.withLock { $0 } == [URL(string: "https://router.example/forum")!])
    }

    @Test func siteControlsSayWhenTheCertificateCouldntBeHad() async throws {
        let fetch = SitePanel.fetchCertificate
        defer { SitePanel.fetchCertificate = fetch }
        SitePanel.fetchCertificate = { _, _ in nil }
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "Offline", spaceID: Library.shared.spaces[0].id)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://offline.example/")))
        let panel = try #require(SitePanel.forTesting(tab: tab))
        defer { panel.close() }
        panel.debugPage("connection")
        func trustLine() -> String { ((panel.debugState["certificate"] as? [String: Any])?["trust"] as? String) ?? "" }
        for _ in 0..<100 where trustLine() == "Checking…" { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(trustLine() == "Couldn’t get the certificate")
    }

    /// Couldn't get it is no dead end: Try Again asks the site once more and shows what it sends.
    @Test func tryAgainAsksTheSiteOnceMore() async throws {
        let data = try #require(Data(base64Encoded: CertificateProblemTests.routerCertificate))
        let certificate = try #require(SecCertificateCreateWithData(nil, data as CFData))
        var made: SecTrust?
        SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, "router.example" as CFString), &made)
        nonisolated(unsafe) let trust = try #require(made)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let fetch = SitePanel.fetchCertificate
        defer { SitePanel.fetchCertificate = fetch }
        SitePanel.fetchCertificate = { _, _ in
            calls.withLock { $0 += 1; return $0 } == 1 ? nil : CertificateDetails.from(trust)
        }
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "Router", spaceID: Library.shared.spaces[0].id)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://router.example/")))
        let panel = try #require(SitePanel.forTesting(tab: tab))
        defer { panel.close() }
        panel.debugPage("connection")
        func trustLine() -> String { ((panel.debugState["certificate"] as? [String: Any])?["trust"] as? String) ?? "" }
        func page() -> CertificatePage? {
            var views: [NSView] = [panel]
            while let view = views.popLast() { if let page = view as? CertificatePage { return page }; views += view.subviews }
            return nil
        }
        for _ in 0..<100 where trustLine() == "Checking…" { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(trustLine() == "Couldn’t get the certificate")
        let shown = try #require(page())
        #expect(shown.debugOffersRetry)
        shown.debugRetry()
        for _ in 0..<100 where trustLine() == "Checking…" || trustLine() == "Couldn’t get the certificate" { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(trustLine() == "Certificate isn’t trusted")
        #expect(!shown.debugOffersRetry)
        #expect(calls.withLock { $0 } == 2)
    }

    /// The certificate page keeps its mark and its words in one place from Checking… to the answer, whatever the
    /// answer is: every state has a mark, so the words never stand alone beside a gap (#656).
    @Test func theCertificatePageKeepsItsWordsInOnePlace() throws {
        let page = CertificatePage(frame: NSRect(x: 0, y: 0, width: 320, height: 480))
        page.onRetry = {}
        let certificate = CertificateDetails.Certificate(name: "example.com", sha256: "AB:CD", isSelfSigned: false)
        var states: [(name: String, mark: NSRect, hasMark: Bool, words: NSRect)] = []
        func note(_ name: String) throws {
            page.needsLayout = true
            page.layoutSubtreeIfNeeded()
            let said = try #require(page.debugState["trust"] as? String)
            #expect(!said.isEmpty, "\(name)")
            let mark = try #require(page.subviews.compactMap { $0 as? NSImageView }.first)
            let words = try #require(page.subviews.compactMap { $0 as? Label }.first { $0.stringValue == said })
            states.append((name, mark.frame, mark.image != nil && !mark.isHidden, words.frame))
        }
        try note("checking")
        page.showUnavailable()
        try note("couldn't get it")
        #expect(page.debugOffersRetry)
        page.debugRetry()
        try note("checking again")
        page.details = CertificateDetails(chain: [certificate], isTrusted: true, failure: nil)
        try note("valid")
        page.details = CertificateDetails(chain: [certificate], isTrusted: false, failure: "“example.com” certificate is not trusted")
        try note("not trusted")
        let first = try #require(states.first)
        #expect(first.words.width > 0 && first.mark.maxX < first.words.minX)
        for state in states {
            #expect(state.hasMark, "\(state.name) has no mark")
            #expect(state.mark == first.mark, "\(state.name): mark \(state.mark), first \(first.mark)")
            #expect(state.words == first.words, "\(state.name): words \(state.words), first \(first.words)")
        }
    }

    /// A pop-up's certificate warning offers "Visit anyway" as a tab's does, and its click trusts that certificate
    /// for that host (#856).
    @Test func aPopUpsWarningLetsTheCertificateThrough() async throws {
        let data = try #require(Data(base64Encoded: CertificateProblemTests.routerCertificate))
        let certificate = try #require(SecCertificateCreateWithData(nil, data as CFData))
        let configuration = WKWebViewConfiguration()
        let store = WKWebsiteDataStore.nonPersistent()
        configuration.websiteDataStore = store
        let webView = PopupWindowController.open(configuration: configuration, features: WKWindowFeatures(), parent: nil, opener: nil)
        let popup = try #require(PopupWindowController.all.first { $0.webView === webView })
        defer { popup.window?.close() }
        let page = try #require(URL(string: "https://router.example:8443/admin"))
        let failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted,
                              userInfo: [NSURLErrorFailingURLErrorKey: page, "NSErrorPeerCertificateChainKey": [certificate]])
        popup.webView(webView, didFailProvisionalNavigation: nil, withError: failure)
        func anyway() async -> [Double]? {
            try? await webView.evaluateJavaScript("(() => { const a = document.querySelector('a.anyway'); if (!a) return null; if (document.getElementById('details').hidden) document.getElementById('toggle').click(); a.scrollIntoView({ block: 'center' }); const r = a.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2] })()") as? [Double]
        }
        var spot: [Double]?
        for _ in 0..<250 where spot == nil {
            spot = await anyway()
            if spot == nil { try await Task.sleep(for: .milliseconds(20)) }
        }
        let point = try #require(spot)
        #expect(webView.url?.host() == "router.example")
        #expect(!CertificateExceptions.allows("router.example", port: 8443, leaf: data, in: store))
        let window = try #require(webView.window)
        let inWindow = webView.convert(NSPoint(x: point[0], y: webView.isFlipped ? point[1] : webView.bounds.height - point[1]), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
        for _ in 0..<250 where !CertificateExceptions.allows("router.example", port: 8443, leaf: data, in: store) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(CertificateExceptions.allows("router.example", port: 8443, leaf: data, in: store))
        #expect(!CertificateExceptions.allows("other.example", port: 8443, leaf: data, in: store))
    }

    /// The fetch itself: nothing for an address that isn't https, and no answer from a closed port is nil, not a hang.
    @Test func askingForACertificateGivesUpPlainly() async throws {
        #expect(await CertificateDetails.fetch(try #require(URL(string: "http://example.com/")), proxies: []) == nil)
        #expect(await CertificateDetails.fetch(try #require(URL(string: "https://127.0.0.1:9/")), proxies: []) == nil)
    }
}

/// Certificate warning reasons: WebKit uses one code for most failures, so the certificate is inspected.
@MainActor
struct CertificateProblemTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: TimeInterval = 86_400

    private func facts(names: [String] = ["example.com"], from: TimeInterval = -30, until: TimeInterval = 30, selfSigned: Bool = false,
                       trusted: Bool? = true) -> ErrorPage.CertificateFacts {
        ErrorPage.CertificateFacts(validFrom: Self.now.addingTimeInterval(from * Self.day), validUntil: Self.now.addingTimeInterval(until * Self.day),
                                   names: names, selfSigned: selfSigned, issuerTrusted: trusted)
    }

    private func problem(_ facts: ErrorPage.CertificateFacts, host: String = "example.com") -> ErrorPage.CertificateProblem {
        ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: facts, host: host, now: Self.now)
    }

    @Test func eachProblemIsToldApart() {
        // expired.badssl.com.
        #expect(problem(facts(until: -2)) == .expired(Self.now.addingTimeInterval(-2 * Self.day)))
        #expect(problem(facts(from: 3)) == .notYetValid(Self.now.addingTimeInterval(3 * Self.day)))
        // wrong.host.badssl.com: *.badssl.com covers one label only.
        #expect(problem(facts(names: ["*.badssl.com", "badssl.com"]), host: "wrong.host.badssl.com") == .wrongHost("*.badssl.com"))
        // self-signed.badssl.com and untrusted-root.badssl.com.
        #expect(problem(facts(selfSigned: true, trusted: false)) == .selfSigned)
        #expect(problem(facts(trusted: false)) == .untrustedIssuer)
        // Nothing specific found: unknown.
        #expect(problem(facts()) == .unknown)
        // Wrong host takes precedence over dates.
        #expect(problem(facts(names: ["other.example"], until: -2)) == .wrongHost("other.example"))
    }

    @Test func withoutTheCertificateTheCodeDecides() {
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateHasBadDate, facts: nil, host: "a.example") == .expired(nil))
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateNotYetValid, facts: nil, host: "a.example") == .notYetValid(nil))
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateHasUnknownRoot, facts: nil, host: "a.example") == .untrustedIssuer)
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: nil, host: "a.example") == .unknown)
        // Unknown reason doesn't blame the address.
        #expect(!ErrorPage.certificateReason(.unknown).contains("different address"))
    }

    @Test func namesCoverTheirHosts() {
        #expect(ErrorPage.certificateNames(["Example.COM."], cover: "example.com"))
        #expect(ErrorPage.certificateNames(["*.badssl.com"], cover: "expired.badssl.com"))
        #expect(!ErrorPage.certificateNames(["*.badssl.com"], cover: "wrong.host.badssl.com"))
        #expect(!ErrorPage.certificateNames(["*.badssl.com"], cover: "badssl.com"))
        #expect(!ErrorPage.certificateNames(["*.com"], cover: "example.com"))
        #expect(!ErrorPage.certificateNames(["example.com"], cover: "example.com.evil.example"))
    }

    /// Test self-signed certificate for router.example and *.router.example, valid until 2126.
    static let routerCertificate = "MIIBuDCCAV2gAwIBAgIUPrec49i1x+2YGiJypUG4pmJW6OUwCgYIKoZIzj0EAwIwGTEXMBUGA1UEAwwOcm91dGVyLmV4YW1wbGUwIBcNMjYxMTE0MTgwNjI1WhgPMjEyNjEwMjExODA2MjVaMBkxFzAVBgNVBAMMDnJvdXRlci5leGFtcGxlMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEbLEEz9qdxFzCf3pJ12sWRzP0f6v/2u/QcNU/eCRJtIDXgxFUEOtNBGf/rknU5mquto4fXMbceSynCsa00DO+4aOBgDB+MB0GA1UdDgQWBBQy4SrtvuTIzFlDDFyArbn0IOG4YzAfBgNVHSMEGDAWgBQy4SrtvuTIzFlDDFyArbn0IOG4YzAPBgNVHRMBAf8EBTADAQH/MCsGA1UdEQQkMCKCDnJvdXRlci5leGFtcGxlghAqLnJvdXRlci5leGFtcGxlMAoGCCqGSM49BAMCA0kAMEYCIQC21V1N7QvFT70kTfiFqnn6wl6HyMbVA7Cl0EsACf0hkwIhALMb256boj0ZFZmSloeA+TuyWQ0++J3FPoA+VdB9ApAV"

    @Test func aCertificateIsRead() throws {
        let data = try #require(Data(base64Encoded: Self.routerCertificate))
        let certificate = try #require(SecCertificateCreateWithData(nil, data as CFData))
        #expect(CertificateDetails.dnsNames(of: certificate) == ["router.example", "*.router.example"])
        let facts = try #require(ErrorPage.certificateFacts(of: [certificate]))
        #expect(facts.selfSigned && facts.issuerTrusted == false)
        #expect(facts.names == ["router.example", "*.router.example"])
        let until = try #require(facts.validUntil)
        #expect(Calendar(identifier: .gregorian).component(.year, from: until) == 2126)
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: facts, host: "nas.router.example", now: now) == .selfSigned)
        // Self-signed is reported for any host, since anyone can name any host.
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: facts, host: "192.168.1.1", now: now) == .selfSigned)
        var signed = facts
        signed.selfSigned = false
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: signed, host: "192.168.1.1", now: now) == .wrongHost("router.example"))
        // The SecTrust from WebKit's error gives the same result.
        var trust: SecTrust?
        SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, "router.example" as CFString), &trust)
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted,
                            userInfo: [NSURLErrorFailingURLPeerTrustErrorKey: try #require(trust)])
        #expect(ErrorPage.certificateFacts(of: error) == facts)
        let page = ErrorPage.html(error: error, url: URL(string: "https://router.example/")!, canGoBack: false, proceedLink: nil, style: "", nonce: "n")
        #expect(page.contains(ErrorPage.escape(ErrorPage.certificateReason(.selfSigned))))
    }

    /// Test self-signed certificate for router.local with IP SANs 192.168.1.1 and fd00::1, valid until 2126.
    static let addressedCertificate = "MIIBpzCCAU6gAwIBAgIUGeZA8ikvkexD6f+4Ht6cLd0Eow0wCgYIKoZIzj0EAwIwFzEVMBMGA1UEAwwMcm91dGVyLmxvY2FsMCAXDTI2MTExNDIyMTMxOFoYDzIxMjYxMDIxMjIxMzE4WjAXMRUwEwYDVQQDDAxyb3V0ZXIubG9jYWwwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAAT+FYMBW6/UJfAkaG24/biEBCwlQGdAxhRtg+0df3M/7XxCBgX7aIZ2ODhEjLW5B4nWg0aIUh2/TuIVCOdseZPHo3YwdDAdBgNVHQ4EFgQUKUS89MkUDX2t7B4ef8rdsp1Y8EswHwYDVR0jBBgwFoAUKUS89MkUDX2t7B4ef8rdsp1Y8EswDwYDVR0TAQH/BAUwAwEB/zAhBgNVHREEGjAYhwTAqAEBhxD9AAAAAAAAAAAAAAAAAAABMAoGCCqGSM49BAMCA0cAMEQCIGD6cgWlWoalnZcswYRxrl0p7qFjOWP8LVWC7iolInWYAiADzodBoweOui0Cz50lgk/QBFydDBGn8PoXaJCJR6O9Cw=="

    /// An IP SAN covers that address.
    @Test func aCertificateForAnAddressCoversIt() throws {
        let data = try #require(Data(base64Encoded: Self.addressedCertificate))
        let certificate = try #require(SecCertificateCreateWithData(nil, data as CFData))
        #expect(CertificateDetails.ipAddresses(of: certificate).count == 2)
        let facts = try #require(ErrorPage.certificateFacts(of: [certificate], checkingIssuer: false))
        #expect(facts.names == ["router.local"])
        #expect(facts.issuerTrusted == nil)
        #expect(ErrorPage.certificate(facts, covers: "192.168.1.1"))
        #expect(ErrorPage.certificate(facts, covers: "[fd00::1]"))
        #expect(ErrorPage.certificate(facts, covers: "router.local"))
        #expect(!ErrorPage.certificate(facts, covers: "192.168.1.2"))
        #expect(!ErrorPage.certificate(facts, covers: "nas.local"))
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: facts, host: "192.168.1.1", now: now) == .selfSigned)
        // Not self-signed: the named address decides.
        var signed = facts
        signed.selfSigned = false
        signed.issuerTrusted = false
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: signed, host: "192.168.1.1", now: now) == .untrustedIssuer)
        #expect(ErrorPage.certificateProblem(code: NSURLErrorServerCertificateUntrusted, facts: signed, host: "192.168.1.2", now: now) == .wrongHost("router.local"))
        // Issuer trust, checked separately off the main thread.
        #expect(ErrorPage.issuerTrusted([certificate], validFrom: facts.validFrom, validUntil: facts.validUntil) == false)
    }

    /// The error page renders before the issuer check and updates after.
    @Test func theWarningDoesntWaitOnTheIssuer() throws {
        let data = try #require(Data(base64Encoded: Self.routerCertificate))
        let certificate = try #require(SecCertificateCreateWithData(nil, data as CFData))
        let facts = try #require(ErrorPage.certificateFacts(of: [certificate], checkingIssuer: false))
        #expect(facts.issuerTrusted == nil && facts.selfSigned)
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted,
                            userInfo: ["NSErrorPeerCertificateChainKey": [certificate]])
        let page = ErrorPage.html(error: error, url: URL(string: "https://router.example/")!, canGoBack: false, proceedLink: nil, style: "", nonce: "n0")
        #expect(page.contains(#"<p class="why" id="why" data-page="n0">"#))
    }

    @Test func aFingerprintBreaksAfterItsColons() {
        let fingerprint = (0..<32).map { String(format: "%02X", $0 * 7 % 256) }.joined(separator: ":")
        let lines = CertificateDetails.fingerprintLines(fingerprint, perLine: 8).components(separatedBy: "\n")
        #expect(lines.count == 4)
        #expect(lines.allSatisfy { !$0.hasPrefix(":") })
        #expect(lines.dropLast().allSatisfy { $0.hasSuffix(":") && $0.split(separator: ":").count == 8 })
        #expect(lines.joined() == fingerprint)
        #expect(CertificateDetails.fingerprintLines(fingerprint, perLine: 32) == fingerprint)
        #expect(CertificateDetails.fingerprintLines(fingerprint, perLine: 16).components(separatedBy: "\n").count == 2)
    }
}

// MARK: - Remembered local servers

extension CertificateTrustTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "CertificateMemoryTests-\(UUID().uuidString)"
        let saved = CertificateExceptions.defaults
        let defaults = UserDefaults(suiteName: name)!
        CertificateExceptions.defaults = defaults
        defer {
            CertificateExceptions.defaults = saved
            defaults.removeScratchSuite(name)
        }
        try body(defaults)
    }

    private func withStore(_ body: (WKWebsiteDataStore) throws -> Void) rethrows {
        let id = UUID()
        let store = WKWebsiteDataStore(forIdentifier: id)
        defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: id) } }
        try body(store)
    }

    @Test func aLocalServersCertificateIsRemembered() {
        withDefaults { _ in
            withStore { store in
                let leaf = Data([1, 2, 3])
                #expect(CertificateExceptions.allow("10.0.0.10", port: 8443, certificate: leaf, in: store))
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).map(\.name) == ["10.0.0.10:8443"])
                #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: store))
                // A remembered choice has no time limit, unlike the ones that last a launch.
                #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: store, now: Date(timeIntervalSinceNow: 60 * 60 * 24 * 400)))
                // Another window, next launch, reads it too.
                let otherID = UUID()
                let other = WKWebsiteDataStore(forIdentifier: otherID)
                defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: otherID) } }
                #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: other))
                // A private window never reads what a normal one remembered.
                #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: .nonPersistent()))
                // Another certificate for the same host isn't the one trusted.
                #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: Data([9]), in: store))
                // Another port on the same host is another server, with its own choice.
                #expect(!CertificateExceptions.allows("10.0.0.10", port: 8081, leaf: leaf, in: store))
                // Removing it brings the warning back, in this window too.
                CertificateExceptions.forgetRemembered(host: "10.0.0.10", port: 8443, of: Profile.defaultID)
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).isEmpty)
                #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: store))
            }
        }
    }

    /// A choice is one profile's: trusting a local server in one profile never warns less in another (#810).
    @Test func aRememberedChoiceIsTheProfilesOwn() {
        let library = Library.shared
        let info = library.addProfile(name: "Certificate trust test")
        let other = Profiles.shared.profile(info.id), first = Profiles.shared.default
        defer {
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        withDefaults { _ in
            let mine = Data([1, 2, 3]), theirs = Data([4, 5, 6])
            #expect(CertificateExceptions.allow("10.0.0.10", port: 8443, certificate: mine, in: first.store))
            #expect(CertificateExceptions.rememberedSites(in: first.id).map(\.name) == ["10.0.0.10:8443"])
            #expect(CertificateExceptions.rememberedSites(in: other.id).isEmpty)
            #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: mine, in: first.store))
            #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: mine, in: other.store))
            #expect(CertificateExceptions.hasException(for: "10.0.0.10", port: 8443, in: first.store))
            #expect(!CertificateExceptions.hasException(for: "10.0.0.10", port: 8443, in: other.store))
            // Trusting it in the other profile is the other's, not the first's.
            #expect(CertificateExceptions.allow("10.0.0.10", port: 8443, certificate: theirs, in: other.store))
            #expect(CertificateExceptions.rememberedSites(in: other.id).map(\.name) == ["10.0.0.10:8443"])
            #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: theirs, in: first.store))
            #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: mine, in: first.store))
            // Removing it in the first profile leaves the other profile's.
            CertificateExceptions.forgetRemembered(host: "10.0.0.10", port: 8443, of: first.id)
            #expect(!CertificateExceptions.hasException(for: "10.0.0.10", port: 8443, in: first.store))
            #expect(CertificateExceptions.rememberedSites(in: first.id).isEmpty)
            #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: theirs, in: other.store))
            #expect(CertificateExceptions.hasException(for: "10.0.0.10", port: 8443, in: other.store))
        }
    }

    /// A profile that's deleted takes the servers trusted in it along; the first profile's stay.
    @Test func aDeletedProfileLeavesNoTrustedServer() {
        let library = Library.shared
        let info = library.addProfile(name: "Certificate trust test")
        let other = Profiles.shared.profile(info.id), first = Profiles.shared.default
        defer {
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        withDefaults { defaults in
            defer { CertificateExceptions.forgetRemembered(host: "10.0.0.12", port: 8443, of: first.id) }
            #expect(CertificateExceptions.allow("10.0.0.12", port: 8443, certificate: Data([1]), in: first.store))
            #expect(CertificateExceptions.allow("10.0.0.11", port: 8443, certificate: Data([2]), in: other.store))
            #expect(defaults.dictionary(forKey: "TrustedCertificates.\(info.id.uuidString)")?.count == 1)
            ProfileKey.forget(info.id, in: defaults)
            #expect(defaults.object(forKey: "TrustedCertificates.\(info.id.uuidString)") == nil)
            #expect(CertificateExceptions.rememberedSites(in: first.id).map(\.name) == ["10.0.0.12:8443"])
        }
    }

    /// A choice kept before there were profiles, app-wide, is still the first profile's choice.
    @Test func aChoiceKeptBeforeProfilesIsTheFirstProfiles() {
        withDefaults { defaults in
            withStore { store in
                let leaf = Data([6, 1, 2])
                defaults.set(["10.0.0.10|8443": leaf.base64EncodedString()], forKey: "TrustedCertificates")
                #expect(CertificateExceptions.hasException(for: "10.0.0.10", port: 8443, in: store))
                #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: store))
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).map(\.name) == ["10.0.0.10:8443"])
            }
        }
    }

    /// A choice kept when it was every profile's stays every profile's that was there then, so nobody is asked again;
    /// a profile made later starts with none (#810).
    @Test func aChoiceKeptBeforeIsEveryExistingProfiles() {
        let library = Library.shared
        let info = library.addProfile(name: "Certificate trust migration test")
        let other = Profiles.shared.profile(info.id), first = Profiles.shared.default
        defer {
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        withDefaults { defaults in
            let leaf = Data([6, 1, 3])
            defaults.set(["10.0.0.10|8443": leaf.base64EncodedString()], forKey: "TrustedCertificates")
            #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: other.store))
            #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: first.store))
            // From now on each profile's list is its own.
            CertificateExceptions.forgetRemembered(host: "10.0.0.10", port: 8443, of: first.id)
            #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: first.store))
            #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: leaf, in: other.store))
            let later = library.addProfile(name: "Certificate trust later test")
            defer {
                library.removeProfile(later.id)
                library.finishedRemovingProfile(later.id)
            }
            #expect(CertificateExceptions.rememberedSites(in: later.id).isEmpty)
        }
    }

    @Test func twoPortsOnOneHostKeepTheirOwnCertificates() {
        withDefaults { _ in
            withStore { store in
                let first = Data([1, 1, 1]), second = Data([2, 2, 2])
                #expect(CertificateExceptions.allow("10.0.0.10", port: 8443, certificate: first, in: store))
                #expect(CertificateExceptions.allow("10.0.0.10", port: 8081, certificate: second, in: store))
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).map(\.name) == ["10.0.0.10:8081", "10.0.0.10:8443"])
                #expect(CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: first, in: store))
                #expect(CertificateExceptions.allows("10.0.0.10", port: 8081, leaf: second, in: store))
                #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: second, in: store))
                // Removing one service leaves the other one trusted.
                CertificateExceptions.forgetRemembered(host: "10.0.0.10", port: 8443, of: Profile.defaultID)
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).map(\.name) == ["10.0.0.10:8081"])
                #expect(!CertificateExceptions.allows("10.0.0.10", port: 8443, leaf: first, in: store))
                #expect(CertificateExceptions.allows("10.0.0.10", port: 8081, leaf: second, in: store))
                // Clearing the site's data removes every port it has.
                CertificateExceptions.forget(in: store, site: "10.0.0.10")
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).isEmpty)
                #expect(!CertificateExceptions.allows("10.0.0.10", port: 8081, leaf: second, in: store))
            }
        }
    }

    @Test func aPublicSiteIsTrustedForThisLaunchOnly() {
        withDefaults { _ in
            withStore { store in
                let leaf = Data([4, 5, 6])
                #expect(CertificateExceptions.allow("example.com", certificate: leaf, in: store))
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).isEmpty)
                #expect(CertificateExceptions.allows("example.com", leaf: leaf, in: store))
                #expect(CertificateExceptions.allows("example.com", leaf: leaf, in: store, now: Date(timeIntervalSinceNow: 60)))
                #expect(!CertificateExceptions.allows("example.com", leaf: leaf, in: store, now: Date(timeIntervalSinceNow: CertificateExceptions.lifetime + 1)))
            }
        }
    }

    @Test func hstsFromAnotherPortEndsTheChoice() {
        withDefaults { _ in
            withStore { store in
                let leaf = Data([3, 3, 3])
                #expect(CertificateExceptions.allow("nas.lan", port: 8443, certificate: leaf, in: store))
                #expect(CertificateExceptions.allows("nas.lan", port: 8443, leaf: leaf, in: store))
                StrictTransport.note("nas.lan", policy: .init(maxAge: 600, includesSubdomains: false), in: store)
                #expect(!CertificateExceptions.allows("nas.lan", port: 8443, leaf: leaf, in: store))
                StrictTransport.forget(in: store, site: "nas.lan")
            }
        }
    }

    @Test func addSiteAcceptsOnlyLocalHTTPS() throws {
        let first = try #require(TrustedCertificateSheet.url(from: "https://10.0.0.10:8443"))
        #expect(first.scheme == "https" && first.host() == "10.0.0.10" && first.port == 8443)
        // A typed address without a scheme is https.
        let second = try #require(TrustedCertificateSheet.url(from: "nas.local:8443"))
        #expect(second.scheme == "https" && second.host() == "nas.local" && second.port == 8443)
        let loopback = try #require(TrustedCertificateSheet.url(from: "https://[::1]:8443"))
        #expect(loopback.host() == "::1" && loopback.port == 8443)
        // Plain http, a public name and a sign-in are refused.
        #expect(TrustedCertificateSheet.url(from: "http://10.0.0.10:8080") == nil)
        #expect(TrustedCertificateSheet.url(from: "https://example.com") == nil)
        #expect(TrustedCertificateSheet.url(from: "https://user:pass@10.0.0.10:8443") == nil)
        #expect(TrustedCertificateSheet.url(from: " ") == nil)
    }

    @Test func onlyLocalServersAreRemembered() {
        withDefaults { _ in
            withStore { store in
                #expect(CertificateExceptions.mayRemember(host: "127.0.0.1", in: store))
                #expect(CertificateExceptions.mayRemember(host: "10.0.0.10", in: store))
                #expect(CertificateExceptions.mayRemember(host: "nas.local", in: store))
                #expect(!CertificateExceptions.mayRemember(host: "example.com", in: store))
                #expect(!CertificateExceptions.mayRemember(host: "127.0.0.1", in: .nonPersistent()))
            }
        }
    }

    @Test func clearingOneSiteTakesItsSavedCertificatesToo() {
        withDefaults { _ in
            withStore { store in
                let leaf = Data([7, 8, 9])
                #expect(CertificateExceptions.allow("nas.local", port: 8443, certificate: leaf, in: store))
                #expect(CertificateExceptions.allow("app.nas.local", port: 8443, certificate: leaf, in: store))
                #expect(CertificateExceptions.allow("other.local", port: 8443, certificate: leaf, in: store))
                CertificateExceptions.forget(in: store, site: "nas.local")
                #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).map(\.name) == ["other.local:8443"])
                #expect(!CertificateExceptions.allows("nas.local", port: 8443, leaf: leaf, in: store))
                #expect(!CertificateExceptions.allows("app.nas.local", port: 8443, leaf: leaf, in: store))
                #expect(CertificateExceptions.allows("other.local", port: 8443, leaf: leaf, in: store))
            }
        }
    }
}
