import AppKit
import Testing
@testable import Zigzag

/// The page shown in place of one that didn't load: which kind of problem each error is, what it offers, how it
/// names the site, and that nothing a site or the system says can get out of its text.
struct ErrorPageTests {
    private func error(_ code: Int, _ domain: String = NSURLErrorDomain, description: String? = nil) -> NSError {
        NSError(domain: domain, code: code, userInfo: description.map { [NSLocalizedDescriptionKey: $0] } ?? [:])
    }

    private let site = URL(string: "https://www.star-history.com/#zigzag")!

    @Test func eachErrorIsItsKindOfProblem() throws {
        let cases: [(NSError, ErrorPage.Kind)] = [
            (error(NSURLErrorNotConnectedToInternet), .offline), (error(NSURLErrorNetworkConnectionLost), .dropped),
            (error(NSURLErrorCannotFindHost), .notFound), (error(NSURLErrorDNSLookupFailed), .notFound),
            (error(NSURLErrorCannotConnectToHost), .refused), (error(NSURLErrorTimedOut), .timedOut),
            (error(NSURLErrorSecureConnectionFailed), .secureFailed),
            (error(NSURLErrorServerCertificateUntrusted), .certificate), (error(NSURLErrorServerCertificateHasBadDate), .certificate),
            (error(NSURLErrorServerCertificateNotYetValid), .certificate), (error(NSURLErrorServerCertificateHasUnknownRoot), .certificate),
            (error(NSURLErrorClientCertificateRequired), .clientCertificate), (error(NSURLErrorHTTPTooManyRedirects), .redirects),
            (error(NSURLErrorBadServerResponse), .broken), (error(NSURLErrorBadURL), .badAddress),
            (error(NSURLErrorFileDoesNotExist), .missingFile), (error(NSURLErrorNoPermissionsToReadFile), .unreadableFile),
            (error(NSURLErrorResourceUnavailable), .unavailable), (error(-99999), .other),
            (error(103, "WebKitErrorDomain"), .port), (error(101, "WebKitErrorDomain"), .badAddress),
            (error(104, "WebKitErrorDomain"), .blocked), (error(105, "WebKitErrorDomain"), .filtered),
            (error(1, ErrorPage.crashDomain), .stopped), (error(7, "SomeOtherDomain"), .other),
            (error(1, ErrorPage.formDomain), .formNotSent),
        ]
        for (error, kind) in cases { #expect(ErrorPage.kind(of: error, url: site) == kind, "\(error.domain) \(error.code)") }
        let gone = try #require(URL(string: "webkit-extension://abc/welcome.html"))
        #expect(ErrorPage.kind(of: error(NSURLErrorResourceUnavailable), url: gone) == .extensionGone)
    }

    /// Only no-https or closed-port errors fall back to http; certificate errors keep the warning.
    @Test func onlyAnHTTPOnlyServerFallsBackToHTTP() {
        #expect(ErrorPage.Kind.allCases.filter(ErrorPage.fallsBackToHTTP) == [.refused, .secureFailed])
        #expect(ErrorPage.fallsBackToHTTP(ErrorPage.kind(of: error(NSURLErrorSecureConnectionFailed), url: site)))
        #expect(ErrorPage.fallsBackToHTTP(ErrorPage.kind(of: error(NSURLErrorCannotConnectToHost), url: site)))
        for code in [NSURLErrorServerCertificateUntrusted, NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost] {
            #expect(!ErrorPage.fallsBackToHTTP(ErrorPage.kind(of: error(code), url: site)), "\(code)")
        }
    }

    @Test func onlyACertificateWarningIsDrawn() {
        for (kind, failure) in cases {
            let page = ErrorPage.html(error: failure, url: site, canGoBack: true, proceedLink: nil, style: "", nonce: "n")
            #expect(page.contains("<svg") == (kind == .certificate), "\(kind)")
            #expect(!page.contains("<footer"), "\(kind)")
            // One filled button at most, first; the rest are plain words, Details last.
            #expect(page.components(separatedBy: "button prominent").count <= 2, "\(kind)")
            #expect(page.contains(#"id="toggle" aria-expanded="false" aria-controls="details""#), "\(kind)")
        }
    }

    @Test func actionsFitTheProblem() {
        #expect(ErrorPage.actions(for: .notFound, canGoBack: false) == [.tryAgain])
        #expect(ErrorPage.actions(for: .notFound, canGoBack: true) == [.tryAgain, .goBack])
        #expect(ErrorPage.actions(for: .offline, canGoBack: true) == [.tryAgain, .goBack])
        #expect(ErrorPage.actions(for: .stopped, canGoBack: false) == [.reload])
        // Going back is the safe choice on a certificate warning, so it leads.
        #expect(ErrorPage.actions(for: .certificate, canGoBack: true) == [.goBack, .tryAgain])
        #expect(ErrorPage.actions(for: .certificate, canGoBack: false) == [.tryAgain])
        #expect(ErrorPage.actions(for: .blocked, canGoBack: true) == [.goBack, .tryAgain])
        // Trying again can't open a closed port or bring back an extension.
        #expect(ErrorPage.actions(for: .port, canGoBack: false).isEmpty)
        #expect(ErrorPage.actions(for: .extensionGone, canGoBack: true) == [.goBack])
    }

    @Test func titlesLeaveTheSiteToItsOwnLine() {
        for kind in ErrorPage.Kind.allCases where kind != .extensionGone {
            let failure = cases[kind] ?? error(-99999)
            let (title, message) = ErrorPage.describe(failure, url: site)
            #expect(!title.contains("star-history") && !message.contains("star-history"), "\(kind)")
            #expect(!title.isEmpty && message.hasSuffix("."), "\(kind)")
        }
    }

    private var cases: [ErrorPage.Kind: NSError] {
        [.offline: error(NSURLErrorNotConnectedToInternet), .notFound: error(NSURLErrorCannotFindHost), .refused: error(NSURLErrorCannotConnectToHost),
         .timedOut: error(NSURLErrorTimedOut), .secureFailed: error(NSURLErrorSecureConnectionFailed),
         .certificate: error(NSURLErrorServerCertificateUntrusted), .clientCertificate: error(NSURLErrorClientCertificateRequired),
         .redirects: error(NSURLErrorHTTPTooManyRedirects), .broken: error(NSURLErrorBadServerResponse), .badAddress: error(NSURLErrorBadURL),
         .port: error(103, "WebKitErrorDomain"), .blocked: error(104, "WebKitErrorDomain"), .filtered: error(105, "WebKitErrorDomain"),
         .missingFile: error(NSURLErrorFileDoesNotExist), .unreadableFile: error(NSURLErrorNoPermissionsToReadFile),
         .unavailable: error(NSURLErrorResourceUnavailable), .stopped: error(1, ErrorPage.crashDomain),
         .proxySignIn: error(NSURLErrorUserAuthenticationRequired), .formNotSent: error(1, ErrorPage.formDomain),
         .dropped: error(NSURLErrorNetworkConnectionLost)]
    }

    @Test func aServerOnThisMacIsntCalledDown() throws {
        let local = try #require(URL(string: "http://127.0.0.1:1/"))
        let refused = error(NSURLErrorCannotConnectToHost)
        #expect(ErrorPage.isOnThisMac(local))
        #expect(ErrorPage.isOnThisMac(try #require(URL(string: "http://localhost:5173/"))))
        #expect(ErrorPage.isOnThisMac(try #require(URL(string: "http://[::1]:8080/"))))
        #expect(!ErrorPage.isOnThisMac(site))
        #expect(ErrorPage.describe(refused, url: local).1.contains("running"))
        #expect(ErrorPage.describe(refused, url: site).1.contains("down"))
    }

    /// A server that hangs up doesn't mean the Mac is offline, least of all one on the Mac itself.
    @Test func aDroppedConnectionIsNotCalledOffline() throws {
        let lost = error(NSURLErrorNetworkConnectionLost)
        for address in ["https://www.star-history.com/", "http://localhost:5173/"] {
            let url = try #require(URL(string: address))
            let (title, message) = ErrorPage.describe(lost, url: url)
            #expect(title == "The connection dropped" && !message.contains("Wi-Fi"), "\(address)")
            #expect(message.contains("running") == ErrorPage.isOnThisMac(url), "\(address)")
        }
        #expect(ErrorPage.actions(for: .dropped, canGoBack: true) == [.tryAgain, .goBack])
        #expect(ErrorPage.describe(error(NSURLErrorNotConnectedToInternet), url: site).0 == "You’re offline")
    }

    @Test func theSiteIsNamedWhole() throws {
        #expect(ErrorPage.siteName(for: site) == "www.star-history.com")
        #expect(ErrorPage.siteName(for: try #require(URL(string: "http://127.0.0.1:1/"))) == "127.0.0.1:1")
        #expect(ErrorPage.siteName(for: try #require(URL(string: "http://[::1]:8080/"))) == "[::1]:8080")
        #expect(ErrorPage.siteName(for: URL(fileURLWithPath: "/tmp/Shanghai Guide.pdf")) == "Shanghai Guide.pdf")
        #expect(ErrorPage.siteName(for: try #require(URL(string: "webkit-extension://abc/page.html"))) == nil)
        // An absurdly long host loses its middle, keeping the end that says whose it is.
        let long = try #require(URL(string: "https://" + String(repeating: "a", count: 80) + ".preview.example-deploys.app/"))
        let name = try #require(ErrorPage.siteName(for: long))
        #expect(name.count == 56)
        #expect(name.hasPrefix("aaaa") && name.hasSuffix(".preview.example-deploys.app") && name.contains("…"))
    }

    /// Only the start of a site's line can be cut: the domain it's registered under is always whole.
    @Test func theSitesLineKeepsWhoseItIs() throws {
        func parts(_ address: String) throws -> [String] {
            let url = try #require(URL(string: address))
            let parts = try #require(ErrorPage.siteParts(for: url))
            return [parts.start, parts.end]
        }
        #expect(try parts("https://paypal.com.login.account-check.evil.co.uk:8443/x") == ["paypal.com.login.account-check.", "evil.co.uk:8443"])
        #expect(try parts("https://www.star-history.com/") == ["www.", "star-history.com"])
        #expect(try parts("https://example.com/") == ["", "example.com"])
        #expect(try parts("http://127.0.0.1:1/") == ["", "127.0.0.1:1"])
        #expect(try parts("http://[::1]:8080/") == ["", "[::1]:8080"])
        #expect(try parts("http://localhost:5173/") == ["", "localhost:5173"])
        #expect(ErrorPage.siteParts(for: URL(fileURLWithPath: "/tmp/Shanghai Guide to Everything.pdf")).map { $0.start + $0.end } == "Shanghai Guide to Everything.pdf")
        let extensionPage = try #require(URL(string: "webkit-extension://abc/page.html"))
        #expect(ErrorPage.siteParts(for: extensionPage) == nil)
    }

    /// Japanese breaks between phrases, never inside a word or before a particle; other languages are left alone.
    @Test func japaneseBreaksBetweenPhrases() {
        let phrases = ErrorPage.phrased("この接続ではプライバシーが保護されません", language: "ja").components(separatedBy: "<wbr>")
        #expect(phrases.joined() == "この接続ではプライバシーが保護されません")
        #expect(phrases.contains("プライバシーが") && phrases.last == "保護されません", "\(phrases)")
        #expect(ErrorPage.phrased("a <b> & c", language: "ja").replacingOccurrences(of: "<wbr>", with: "") == "a &lt;b&gt; &amp; c")
        #expect(ErrorPage.phrased("此连接不是私密连接", language: "zh-Hans") == "此连接不是私密连接")
    }

    /// The path to a setting is never broken at its ›, nor inside its quotes in Chinese and Japanese.
    @Test func thePathToASettingHoldsTogether() {
        let mark = "\u{a0}›\u{a0}"
        #expect(ErrorPage.phrased("another server in Settings › Network, then", language: "en") == "another server in Settings\(mark)Network, then")
        let phrases = ErrorPage.phrased("接続を確認するか、設定 › ネットワークで別のサーバを選んでから", language: "ja").components(separatedBy: "<wbr>")
        #expect(phrases.contains { $0.hasPrefix("設定\(mark)ネット") }, "\(phrases)")
        let quoted = ErrorPage.phrased("機能拡張のものです。「設定 › 機能拡張」でもう一度オンにするか", language: "ja").components(separatedBy: "<wbr>")
        #expect(quoted.contains { $0.hasPrefix("「設定\(mark)機能拡張」") }, "\(quoted)")
        #expect(ErrorPage.phrased("或在“设置 › 网络”中选择", language: "zh-Hans") == #"或在<span class="path">“设置"# + mark + "网络”</span>中选择")
        #expect(ErrorPage.phrased("或在「設定 › 網路」中選擇", language: "zh-Hant") == #"或在<span class="path">「設定"# + mark + "網路」</span>中選擇")
    }

    @Test func nothingGetsOutOfItsText() {
        #expect(ErrorPage.escape(#"<script>"a" & 'b'</script>"#) == "&lt;script&gt;&quot;a&quot; &amp; &#39;b&#39;&lt;/script&gt;")
        let hostile = URL(string: "https://example.com/%3Cscript%3Ealert(1)%3C/script%3E?q=%22%3E%3Cimg")!
        let failure = error(NSURLErrorCannotFindHost, description: #"<img src=x onerror="alert(1)">"#)
        let page = ErrorPage.html(error: failure, url: hostile, canGoBack: true, proceedLink: nil, style: "", nonce: "n0nce")
        #expect(!page.contains("<img"))
        #expect(page.contains("&lt;img src=x onerror=&quot;alert(1)&quot;&gt;"))
        // One script, allowed by its nonce; nothing loads from anywhere.
        #expect(page.components(separatedBy: "<script").count == 2)
        #expect(page.contains(#"<script nonce="n0nce">"#) && page.contains("script-src 'nonce-n0nce'") && page.contains("default-src 'none'"))
        #expect(!page.contains("http://") && !page.contains("src=\"http"))
        #expect(page.contains(#"data-action="try-again""#) && page.contains(#"data-action="go-back""#))
    }

    @Test func onlyACertificateWarningOffersAWayThrough() throws {
        let url = try #require(URL(string: "https://router.local:8443/"))
        let link = try #require(CertificateExceptions.proceedLink(for: url, nonce: "abc"))
        let warning = ErrorPage.html(error: error(NSURLErrorServerCertificateHasUnknownRoot), url: url, canGoBack: false, proceedLink: link,
                                     style: "", nonce: "n")
        #expect(warning.contains(#"class="button quiet anyway" href="zigzag-proceed://router.local:8443/?zigzag-nonce=abc""#))
        #expect(warning.contains("router"))
        let plain = ErrorPage.html(error: error(NSURLErrorCannotFindHost), url: url, canGoBack: false, proceedLink: nil, style: "", nonce: "n")
        #expect(!plain.contains("quiet anyway") && !plain.contains(CertificateExceptions.scheme))
    }

    @Test func technicalDetailsSayWhatTheSystemSaid() {
        let text = ErrorPage.technical(error(NSURLErrorCannotFindHost, description: "A server with the specified hostname could not be found."), url: site)
        #expect(text == "A server with the specified hostname could not be found.\nNSURLErrorDomain -1003\nhttps://www.star-history.com/#zigzag")
    }

    @Test func onlyComingBackOnlineRetries() {
        var gate = OfflineRetry.Gate()
        // Online from the first word: nothing changed, so nothing reloads in a loop.
        let retries = [true, false, false, true, true].map { gate.note(online: $0) }
        // Only the network coming back after being gone.
        #expect(retries == [false, false, false, true, false])
    }

    /// The error page's words, and a loading page's name, on each space's card (#1029): they keep 4.5:1 on its ground in
    /// a light and a dark window, Increase Contrast on or off. The ground is solid whatever the space is, glass too, and
    /// light or dark as the window is.
    @MainActor @Test func theWordsReadOnEverySpacesSurface() throws {
        func rgba(_ css: String, _ name: String) -> (NSColor, CGFloat)? {
            guard let range = css.range(of: "--\(name): rgba(", options: .backwards) else { return nil }
            let parts = css[range.upperBound...].prefix { $0 != ")" }.split(separator: ",").compactMap { Double($0) }
            guard parts.count == 4 else { return nil }
            return (NSColor(srgbRed: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: 1), CGFloat(parts[3]))
        }
        func over(_ ink: (NSColor, CGFloat), _ ground: NSColor) -> NSColor {
            let (c, a) = ink
            return NSColor(srgbRed: c.redComponent * a + ground.redComponent * (1 - a), green: c.greenComponent * a + ground.greenComponent * (1 - a),
                           blue: c.blueComponent * a + ground.blueComponent * (1 - a), alpha: 1)
        }
        var spaces = SpaceColor.palette.map { SpaceInfo(name: $0.rawValue, color: $0).withDefaultColors($0) }
        for hue in stride(from: 0.0, to: 1.0, by: 1.0 / 12) {
            for intensity in [0.2, 0.6, 1.0] {
                var solid = SpaceInfo(name: "custom \(hue) \(intensity)", color: .sky)
                solid.hue = hue
                solid.intensity = intensity
                spaces.append(solid)
                // A light custom color, light in a dark window too.
                var light = solid
                light.name += " light"
                light.brightness = 0.1
                spaces.append(light)
            }
        }
        for space in spaces.prefix(2) {
            var glass = space
            (glass.name, glass.translucency, glass.clearGlass) = (space.name + " glass", 1, true)
            spaces.append(glass)
        }
        defer { Tokens.Contrast.debugOverride = nil }
        var checked = 0
        for (space, high) in spaces.flatMap({ space in [false, true].map { (space, $0) } }) {
            Tokens.Contrast.debugOverride = high
            let theme = Brand.Theme.of(space)
            #expect(ErrorPage.style(theme: theme).contains("html, body { background: transparent; }"))
            for window in [NSAppearance.Name.aqua, .darkAqua] {
                let css = ErrorPage.surface(theme: theme, window: window)
                let text = try #require(rgba(css, "text"), "\(space.name): no text color"), muted = try #require(rgba(css, "muted"))
                let look = try #require(NSAppearance(named: window)), night = window == .darkAqua
                let g = LoadingCardView.ground(of: space, isPrivate: false).resolved(in: look)
                let what = "\(space.name) \(window.rawValue)\(high ? " high contrast" : "")"
                #expect(g.alphaComponent == 1, "\(what): see-through")
                #expect(night ? Brand.relativeLuminance(g) < 0.03 : Brand.relativeLuminance(g) > 0.8, "\(what): \(g)")
                checked += 1
                #expect(Brand.contrast(over(text, g), g) >= 4.5, "\(what): text \(Brand.contrast(over(text, g), g))")
                #expect(Brand.contrast(over(muted, g), g) >= 4.5, "\(what): quiet words \(Brand.contrast(over(muted, g), g))")
                let name = theme.onWash.quietInk.resolved(in: look)
                #expect(Brand.contrast(over((name, name.alphaComponent), g), g) >= 4.5, "\(what): a loading page's name")
            }
        }
        #expect(checked > 40, "only \(checked) checked")
    }

    /// The filled button on Zigzag's own pages is a step lighter under the pointer and deeper pressed, as the app's is.
    @MainActor @Test func thePagesMainButtonLightensUnderThePointer() throws {
        let theme = Brand.Theme(hue: 0.6), css = ErrorPage.style(theme: theme)
        func mixed(_ state: String, _ accent: NSColor) throws -> Double {
            let rule = try #require(css.range(of: ".button.prominent:\(state) { background: color-mix(in srgb, var(--accent) "))
            let parts = css[rule.upperBound...].prefix { $0 != ")" }.components(separatedBy: "%, ")
            let share = try #require(parts.first.flatMap { Double($0) }), tone: CGFloat = try #require(["white": 1, "black": 0][parts.last ?? ""])
            return Brand.relativeLuminance(accent.mixed(1 - share / 100, with: NSColor(srgbRed: tone, green: tone, blue: tone, alpha: 1)))
        }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let accent = theme.accent.resolved(in: try #require(NSAppearance(named: name))), rest = Brand.relativeLuminance(accent)
            #expect(try mixed("hover", accent) > rest, "\(name.rawValue)")
            #expect(try mixed("active", accent) < rest, "\(name.rawValue)")
        }
        let button = PillButton(title: "Try Again", style: .prominent)
        button.appearance = NSAppearance(named: .aqua)
        button.tint = theme.accent
        func fill() throws -> Double {
            Brand.relativeLuminance(try #require(button.layer?.backgroundColor.flatMap { NSColor(cgColor: $0) }?.usingColorSpace(.sRGB)))
        }
        let rest = try fill()
        button.isHovered = true
        #expect(try fill() > rest)
    }

    @MainActor @Test func anErrorPagesTabWearsAWarning() throws {
        // A certificate warning shows the warning icon, not the last page's.
        let page = try #require(URL(string: "https://expired.badssl.com/"))
        #expect(Tab.immediateIcon(for: page, errorPage: true) === Tab.errorPageIcon)
        #expect(Tab.errorPageIcon != nil)
        // Other pages keep their own icon.
        let settings = try #require(URL(string: "zigzag://settings"))
        #expect(Tab.immediateIcon(for: settings, errorPage: false) !== Tab.errorPageIcon)
        #expect(Tab.immediateIcon(for: settings, errorPage: false) != nil)
    }
}
