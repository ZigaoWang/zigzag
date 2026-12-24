import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Pictures of a page's place before it shows and of each error page (#1029), in three spaces, light and dark, with
/// how they looked before: written to build/test-logs/shots as `surface-<space>-<what>-<look>.png`. Drawn in process:
/// the window's layers, then the page's own picture where it shows, over a stand-in desktop for see-through glass.
@MainActor @Suite(.serialized)
struct PageSurfaceShots {
    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async throws {
        let start = Date()
        while !condition(), Date().timeIntervalSince(start) < seconds { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// The window as it shows: its layers, and the page's picture over its place while the page is seen.
    private func shot(_ controller: BrowserWindowController, _ tab: Tab, _ name: String) async throws {
        let root = controller.root
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        CATransaction.flush()
        var page: NSImage?
        var place = NSRect.zero
        if let webView = tab.webView, webView.alphaValue > 0, webView.window != nil {
            page = try await webView.takeSnapshot(configuration: nil)
            place = webView.convert(webView.bounds, to: root)
        }
        let layer = try #require(root.layer)
        let scale: CGFloat = 2, size = root.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let graphics = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let context = graphics.cgContext
        context.scaleBy(x: scale, y: scale)
        // A desktop for see-through glass to show.
        NSGradient(colors: [NSColor(srgbRed: 0.55, green: 0.6, blue: 0.68, alpha: 1), NSColor(srgbRed: 0.72, green: 0.66, blue: 0.6, alpha: 1)])?
            .draw(in: NSRect(origin: .zero, size: size), angle: -60)
        context.saveGState()
        if root.isFlipped { context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1) }
        // The page's own picture goes over its place below: drawn here too, see-through parts would count twice.
        tab.webView?.isHidden = page != nil
        layer.render(in: context)
        tab.webView?.isHidden = false
        context.restoreGState()
        if let page {
            let rect = root.isFlipped ? NSRect(x: place.minX, y: size.height - place.maxY, width: place.width, height: place.height) : place
            page.draw(in: rect)
        }
        NSGraphicsContext.restoreGraphicsState()
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: FirstHourShots.shots, withIntermediateDirectories: true)
        try png.write(to: FirstHourShots.shots.appendingPathComponent("surface-\(name).png"))
    }

    /// An error page as Zigzag shows one, or (`before`) as it looked before #1029: Zigzag's page style on WebKit's own ground.
    private func showError(_ error: NSError, proxy: ProxyCheck.Route? = nil, proceed: Bool = false, in tab: Tab, space: SpaceInfo, before: Bool) async throws {
        let page = try #require(tab.webView)
        let url = try #require(URL(string: "https://example.com/some/page"))
        let theme = Brand.Theme.of(space)
        let html = ErrorPage.html(error: error, url: url, canGoBack: true, proceedLink: proceed ? URL(string: "https://example.com/") : nil, proxy: proxy,
                                  style: before ? PageStyle.css(theme: theme) : ErrorPage.style(theme: theme), nonce: "shot")
        let load = page.loadSimulatedRequest(URLRequest(url: url), responseHTML: html)
        if !before { ErrorPage.expect(load, in: page) }
        try await until { page.isLoading == false && tab.pageShows && tab.showsErrorDocument == !before }
        try await Task.sleep(for: .milliseconds(500))
    }

    @Test func eachSpaceLightAndDark() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        var coral = Library.shared.addSpace(name: "Coral", color: .coral)
        coral.hue = 0.03
        coral.intensity = 0.55
        coral.translucency = nil
        Library.shared.setLook(coral)
        func custom(_ name: String, hue: Double, depth: Double) -> SpaceInfo {
            var space = Library.shared.addSpace(name: name, color: .graphite).withDefaultColors(.graphite)
            space.hue = hue
            space.tint = nil
            space.brightness = depth
            Library.shared.setLook(space)
            return Library.shared.space(space.id) ?? space
        }
        let spaces = [Library.shared.addSpace(name: "Azure", color: .azure), Library.shared.addSpace(name: "Navy", color: .navy),
                      Library.shared.space(coral.id) ?? coral, custom("Pale", hue: 0.35, depth: 0.12), custom("Deep", hue: 0.75, depth: 0.85)]
        let errors: [(String, NSError, ProxyCheck.Route?, Bool)] = [
            ("cant-connect", NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost), nil, false),
            ("timed-out", NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut), nil, false),
            ("not-private", NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted), nil, true),
            ("proxy", NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost), .manual(server: "127.0.0.1:7890"), false),
            ("secure-dns", NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost), .secureDNS(server: "Cloudflare"), false),
            ("crashed", NSError(domain: ErrorPage.crashDomain, code: 1), nil, false),
            ("blocked", NSError(domain: "WebKitErrorDomain", code: 104), nil, false),
        ]
        for space in spaces {
            for dark in [false, true] {
                let look = dark ? "dark" : "light"
                // The Mac's own mode: the window takes its space's light or dark over it, as it does for real.
                let mac = NSApp.appearance
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                defer { NSApp.appearance = mac }
                let manager = TabManager(spaceID: space.id)
                defer { manager.invalidate() }
                let first = Tab(url: address.appendingPathComponent("ffe0c0"), title: "First", spaceID: space.id)
                manager.adopt([first], in: space.id)
                manager.select(first)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
                defer { controller.window?.close() }
                controller.window?.orderBack(nil)
                try await until { first.pageShows && first.webView?.isLoading == false }
                let name = space.name.lowercased()

                // Loading: the surface now, WebKit's blank page before.
                let loading = manager.newTab(url: address.appendingPathComponent("d0e8ff/slow"), select: true)
                try await Task.sleep(for: .milliseconds(300))
                try await shot(controller, loading, "\(name)-loading-after-\(look)")
                loading.webView?.alphaValue = 1
                try await shot(controller, loading, "\(name)-loading-before-\(look)")
                try await until { loading.pageShows }

                for (kind, error, proxy, proceed) in errors {
                    try await showError(error, proxy: proxy, proceed: proceed, in: loading, space: space, before: false)
                    try await shot(controller, loading, "\(name)-\(kind)-after-\(look)")
                    // Details open, the reason, the system's words and Visit anyway under it.
                    if kind == "not-private" || kind == "secure-dns" {
                        _ = try await loading.webView?.evaluateJavaScript("document.getElementById('toggle').click()")
                        try await Task.sleep(for: .milliseconds(300))
                        try await shot(controller, loading, "\(name)-\(kind)-details-after-\(look)")
                    }
                    if kind == "not-private" {
                        controller.root.setSidebarForm(.folded, animated: false)
                        try await Task.sleep(for: .milliseconds(400))
                        try await shot(controller, loading, "\(name)-folded-after-\(look)")
                        controller.root.setSidebarForm(.full, animated: false)
                        controller.root.showsTopBar = true
                        try await Task.sleep(for: .milliseconds(400))
                        try await shot(controller, loading, "\(name)-bar-after-\(look)")
                        controller.root.showsTopBar = false
                        try await Task.sleep(for: .milliseconds(300))
                    }
                }
            }
        }
    }

    /// Error pages in other languages, narrow places, a long host and Increase Contrast, on plain colors:
    /// `error-<what>-<width>.png`.
    @Test func wordsAndWidths() async throws {
        let failures: [(String, NSError, ProxyCheck.Route?)] = [
            ("cert", NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted), nil),
            ("dns", NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost), .secureDNS(server: "Cloudflare")),
        ]
        var light = SpaceInfo(name: "Light", color: .sky), deep = SpaceInfo(name: "Deep", color: .sky)
        (light.hue, light.brightness) = (0.03, 0.2)
        (deep.hue, deep.brightness) = (0.62, 0.85)
        let long = "https://a-very-long-subdomain-name-for-a-preview-deploy-of-some-project-1234567890.preview.example-deploys.app/x"
        for language in ["en", "de", "ru", "zh-Hans", "ja", "ko", "long", "contrast"] {
            let strings = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
            for (name, error, proxy) in failures {
                for size in [NSSize(width: 860, height: 700), NSSize(width: 428, height: 700), NSSize(width: 320, height: 520)] {
                    let space = name == "cert" ? light : deep
                    if language == "contrast" { Tokens.Contrast.debugOverride = true }
                    defer { Tokens.Contrast.debugOverride = nil }
                    let url = try #require(URL(string: language == "long" ? long : "https://example.com/some/page"))
                    var html = ErrorPage.html(error: error, url: url, canGoBack: true, proceedLink: name == "cert" ? URL(string: "https://example.com/") : nil,
                                              proxy: proxy, style: ErrorPage.style(theme: Brand.Theme.of(space)), nonce: "n")
                    if let strings {
                        html = html.replacingOccurrences(of: #"<html lang="en">"#, with: #"<html lang="\#(language)">"#)
                        let (title, message) = ErrorPage.describe(error, url: url, proxy: proxy)
                        for word in [title, message, "Go Back", "Try Again", "Details", "Copy", "Copied", "Visit this site anyway", "The site’s certificate can’t be trusted."] {
                            var said = strings.localizedString(forKey: word, value: word, table: nil)
                            if word == message, let proxy, case .secureDNS(let server) = proxy {
                                let key = message.replacingOccurrences(of: server, with: "%@")
                                said = strings.localizedString(forKey: key, value: message, table: nil).replacingOccurrences(of: "%@", with: server)
                            }
                            html = html.replacingOccurrences(of: ErrorPage.phrased(word, language: "en"), with: ErrorPage.phrased(said, language: language))
                        }
                    }
                    let page = WKWebView(frame: NSRect(origin: .zero, size: size))
                    let host = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
                    host.isReleasedWhenClosed = false
                    host.appearance = space.windowAppearance
                    host.contentView = page
                    host.orderBack(nil)
                    defer { host.close() }
                    page.loadHTMLString(html.replacingOccurrences(of: "background: transparent;", with: "background: \(DarkPages.hex(space.inOwnLook(space.background)));"), baseURL: nil)
                    try await Task.sleep(for: .milliseconds(100))
                    try await until { !page.isLoading }
                    for open in [false, true] {
                        if open { _ = try await page.evaluateJavaScript("document.getElementById('toggle').click()") }
                        try await Task.sleep(for: .milliseconds(150))
                        let picture = try await page.takeSnapshot(configuration: nil)
                        let png = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
                        try FileManager.default.createDirectory(at: FirstHourShots.shots, withIntermediateDirectories: true)
                        try png.write(to: FirstHourShots.shots.appendingPathComponent("error-\(name)-\(language)-\(Int(size.width))\(open ? "-open" : "").png"))
                    }
                }
            }
        }
    }
}
