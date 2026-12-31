import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Translating a page with more than one language in it (#197): the parts not in your language are translated,
/// the parts already in it are left alone, and a page only says it's already in your language when all of it is.
@MainActor
struct PageTranslatorTests {
    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    private func page(_ html: String, scripts: [WKUserScript] = []) async -> (WKWebView, Loading) {
        let configuration = WKWebViewConfiguration()
        scripts.forEach(configuration.userContentController.addUserScript)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://example.com/"))
        }
        return (webView, loading)
    }

    private static let english = Locale.Language(identifier: "en")
    private static let chinese = Locale.Language(identifier: "zh-Hans")

    /// An English page with a paragraph of Chinese and a quote in Japanese.
    static let englishWithChineseAndJapanese = """
    <html><body>
    <nav><a href="/">Home</a> <a href="/news">News</a></nav>
    <h1>Notes from a week in Shanghai</h1>
    <p>We spent most of the week walking along the river and eating far too many dumplings. The weather was warm and
    the evenings were long, so we stayed out late every night and saw a different part of the city each time.</p>
    <p id="zh">上海是一座充满活力的城市，外滩的夜景非常美丽。我们每天晚上都在江边散步，品尝当地的小吃，感受这座城市独特的魅力。</p>
    <blockquote id="ja">旅はいつも新しい発見をくれる。知らない街を歩くと、自分のことも少しずつわかってくる。</blockquote>
    <p>Next time we want to take the train out to the water towns, which everyone told us not to miss.</p>
    <pre><code>let city = "上海"</code></pre>
    <input value="上海是一座城市">
    <div contenteditable="true">我在这里写的东西不应该被翻译</div>
    </body></html>
    """

    /// A Chinese page with English code blocks and a short English button.
    static let chineseWithCode = """
    <html><body>
    <h1>如何在终端里安装这个工具</h1>
    <p>首先打开终端，然后输入下面的命令。安装完成以后，重新启动终端，就可以开始使用了。如果遇到问题，请查看常见问题页面。</p>
    <pre><code>brew install example-tool
    example-tool --version</code></pre>
    <p>安装好之后，你可以用下面这行命令检查它是否正常工作，输出应该显示当前的版本号。</p>
    <code>example-tool doctor</code>
    <button>Copy</button>
    </body></html>
    """

    private func texts(_ text: PageTranslator.PageText, _ group: PageTranslator.Group?) -> [String] {
        (group?.pieces ?? []).map { text.pieces[$0] }
    }

    // MARK: Pages in a real web view

    @Test func anEnglishPageHasJustItsChineseAndJapaneseTranslatedIntoEnglish() async throws {
        let (webView, loading) = await page(Self.englishWithChineseAndJapanese)
        defer { _ = loading }
        let language = await PageTranslator.pageLanguage(of: webView)
        #expect(language?.languageCode == .english)
        let text = await PageTranslator.text(in: webView)
        // Code, fields and what you're editing are never read for translating.
        #expect(!text.pieces.contains { $0.contains("let city") || $0.contains("不应该") || $0 == "上海是一座城市" })
        let groups = PageTranslator.plan(text, page: language, into: Self.english)
        #expect(groups.count == 2)
        #expect(groups.map { $0.source.languageCode } == [.chinese, .japanese])
        #expect(texts(text, groups.first).count == 1 && texts(text, groups.first).first?.hasPrefix("上海是") == true)
        #expect(texts(text, groups.last).first?.hasPrefix("旅は") == true)
        // English, including the menu's short words, is left alone.
        let chosen = Set(groups.flatMap(\.pieces))
        #expect(!chosen.contains { text.pieces[$0] == "Home" || text.pieces[$0].hasPrefix("We spent") })
    }

    @Test func intoChineseTheEnglishIsTranslatedAndTheChineseLeftAlone() async throws {
        let (webView, loading) = await page(Self.englishWithChineseAndJapanese)
        defer { _ = loading }
        let language = await PageTranslator.pageLanguage(of: webView)
        let text = await PageTranslator.text(in: webView)
        let groups = PageTranslator.plan(text, page: language, into: Self.chinese)
        #expect(groups.map { $0.source.languageCode } == [.english, .japanese])
        let english = texts(text, groups.first)
        #expect(english.contains("Home") && english.contains { $0.hasPrefix("We spent") })
        #expect(!english.contains { $0.hasPrefix("上海是") })
    }

    @Test func aChinesePageWithCodeIsAlreadyInChinese() async throws {
        let (webView, loading) = await page(Self.chineseWithCode)
        defer { _ = loading }
        let language = await PageTranslator.pageLanguage(of: webView)
        #expect(language?.languageCode == .chinese)
        let text = await PageTranslator.text(in: webView)
        #expect(!text.pieces.contains { $0.contains("brew") || $0.contains("doctor") })
        // Nothing to translate: the page says it's already in Chinese.
        #expect(PageTranslator.plan(text, page: language, into: Self.chinese).isEmpty)
        // Into English, the Chinese is translated; the code stays as it is.
        let groups = PageTranslator.plan(text, page: language, into: Self.english)
        #expect(groups.count == 1 && groups.first?.source.languageCode == .chinese)
        #expect(texts(text, groups.first).contains { $0.hasPrefix("首先") })
    }

    /// A formula's letters, and a drawing's own styles, are never handed over; a drawing's labels are.
    @Test func formulasAndADrawingsStylesAreLeftAlone() async throws {
        let (webView, loading) = await page("""
        <html><body><p>La formule suivante est connue de tous.</p>
        <math><mi>sin</mi><mo>(</mo><mi>x</mi><mo>)</mo><mtext>pour tout x</mtext></math>
        <svg width="200" height="60"><style>.label { fill: red }</style><script type="text/plain">let label = 1</script><text class="label" x="5" y="30">Hauteur du triangle</text></svg>
        </body></html>
        """)
        defer { _ = loading }
        let text = await PageTranslator.text(in: webView)
        #expect(text.pieces == ["La formule suivante est connue de tous.", "Hauteur du triangle"])
    }

    @Test func translationsLandInPlaceAndTheOriginalComesBack() async throws {
        let (webView, loading) = await page(Self.englishWithChineseAndJapanese)
        defer { _ = loading }
        let text = await PageTranslator.text(in: webView)
        let groups = PageTranslator.plan(text, page: Self.english, into: Self.english)
        let zh = try #require(groups.first?.pieces.first)
        await PageTranslator.apply([zh: "Shanghai is a lively city."], in: webView)
        #expect(try await webView.evaluateJavaScript("document.getElementById('zh').textContent") as? String == "Shanghai is a lively city.")
        #expect(try await webView.evaluateJavaScript("document.getElementById('ja').textContent")as? String == "旅はいつも新しい発見をくれる。知らない街を歩くと、自分のことも少しずつわかってくる。")
        PageTranslator.restore(in: webView)
        try await Task.sleep(for: .milliseconds(100))
        #expect((try await webView.evaluateJavaScript("document.getElementById('zh').textContent") as? String)?.hasPrefix("上海是") == true)
    }

    // MARK: Pages that change while translated

    /// Stands in for Apple's translation: each piece comes back marked, so what was translated shows.
    private func fakeTranslate(_ text: PageTranslator.PageText, in webView: WKWebView) async {
        var translations: [Int: String] = [:]
        for (index, piece) in text.pieces.enumerated() { translations[index] = "EN " + piece }
        await PageTranslator.apply(translations, in: webView)
    }

    /// Waits up to `seconds` for `done` to turn true.
    private func waitFor(_ seconds: Double = 3, _ done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { try? await Task.sleep(for: .milliseconds(50)) }
        return done()
    }

    private final class Heard { var count = 0 }

    /// Puts the page in a window on screen, as the tab you're looking at: a page out of a window counts as hidden,
    /// and a hidden page isn't followed.
    private func onScreen(_ webView: WKWebView) async -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Off screen it would count as hidden whatever its place, unless WebKit is told not to look.
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if webView.responds(to: occlusion) {
            typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(webView.method(for: occlusion), to: SetBool.self)(webView, occlusion, false)
        }
        window.contentView?.addSubview(webView)
        window.orderFrontRegardless()
        _ = await visibility(of: webView, becomes: "visible")
        return window
    }

    private func visibility(of webView: WKWebView, becomes wanted: String) async -> Bool {
        for _ in 0..<100 {
            if (try? await webView.evaluateJavaScript("document.visibilityState")) as? String == wanted { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private func pageText(_ webView: WKWebView, _ selector: String) async throws -> String? {
        try await webView.evaluateJavaScript("document.querySelector('\(selector)').textContent") as? String
    }

    @Test func textAddedOrChangedWhileTranslatedIsTranslatedToo() async throws {
        let (webView, loading) = await page("<html><body><main><p id='first'>Bonjour tout le monde, voici le premier article de la page.</p></main></body></html>")
        defer { _ = loading }
        let window = await onScreen(webView)
        defer { window.orderOut(nil) }
        let heard = Heard()
        PageTranslator.follow(webView) { heard.count += 1 }
        defer { PageTranslator.follow(webView, nil) }
        let first = await PageTranslator.text(in: webView, watching: true)
        #expect(first.pieces == ["Bonjour tout le monde, voici le premier article de la page."])
        await fakeTranslate(first, in: webView)
        _ = try await webView.evaluateJavaScript("""
        const more = document.createElement('article');
        more.innerHTML = '<p id="added">Un nouvel article arrive en bas.</p><pre><code>let x = "bonjour"</code></pre><input value="champ">'
          + '<div contenteditable="true">texte en cours</div><p translate="no">Nom propre</p><p class="notranslate">Marque déposée</p>';
        document.querySelector('main').appendChild(more); 0
        """)
        #expect(await waitFor { heard.count > 0 })
        // Only what's new, and none of what's never translated.
        let added = await PageTranslator.more(in: webView)
        #expect(added.pieces == ["Un nouvel article arrive en bas."])
        await fakeTranslate(added, in: webView)
        #expect(try await pageText(webView, "#added") == "EN Un nouvel article arrive en bas.")
        #expect(try await pageText(webView, "#first") == "EN Bonjour tout le monde, voici le premier article de la page.")
        // Zigzag's own writes never come back to be translated again.
        heard.count = 0
        try await Task.sleep(for: .milliseconds(700))
        #expect(heard.count == 0)
        #expect(await PageTranslator.more(in: webView).pieces.isEmpty)
        // Text the page changes is translated again.
        _ = try await webView.evaluateJavaScript("document.getElementById('first').firstChild.nodeValue = 'Le texte a changé depuis.'; 0")
        #expect(await waitFor { heard.count > 0 })
        #expect(await PageTranslator.more(in: webView).pieces == ["Le texte a changé depuis."])
        PageTranslator.restore(in: webView)
    }

    @Test func aNewRouteIsTranslatedAndShowOriginalPutsAllOfItBack() async throws {
        let (webView, loading) = await page("<html><body><main><p id='home'>Bienvenue sur la page d’accueil du site.</p></main></body></html>")
        defer { _ = loading }
        let window = await onScreen(webView)
        defer { window.orderOut(nil) }
        let heard = Heard()
        PageTranslator.follow(webView) { heard.count += 1 }
        defer { PageTranslator.follow(webView, nil) }
        await fakeTranslate(await PageTranslator.text(in: webView, watching: true), in: webView)
        _ = try await webView.evaluateJavaScript("""
        history.pushState({}, '', '/articles/1');
        document.querySelector('main').innerHTML = '<h1 id="title">Un article sur une autre route</h1><p id="body">Le contenu de la nouvelle route arrive sans recharger la page.</p>'; 0
        """)
        #expect(webView.url?.path == "/articles/1")
        #expect(await waitFor { heard.count > 0 })
        let route = await PageTranslator.more(in: webView)
        #expect(route.pieces == ["Un article sur une autre route", "Le contenu de la nouvelle route arrive sans recharger la page."])
        await fakeTranslate(route, in: webView)
        #expect(try await pageText(webView, "#title") == "EN Un article sur une autre route")
        // Show Original: what was translated later comes back too, and the page is no longer followed.
        PageTranslator.restore(in: webView)
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await pageText(webView, "#title") == "Un article sur une autre route")
        #expect(try await pageText(webView, "#body") == "Le contenu de la nouvelle route arrive sans recharger la page.")
        heard.count = 0
        _ = try await webView.evaluateJavaScript("document.querySelector('main').insertAdjacentHTML('beforeend', '<p>Encore un paragraphe en français.</p>'); 0")
        try await Task.sleep(for: .milliseconds(700))
        #expect(heard.count == 0)
        #expect(await PageTranslator.more(in: webView).pieces.isEmpty)
    }

    /// A translated tab in the background doesn't translate what its page keeps changing; it catches up when shown.
    @Test func aHiddenTranslatedPageWaitsUntilItShows() async throws {
        let (webView, loading) = await page("<html><body><main><p id='first'>Bonjour tout le monde, voici le premier article de la page.</p></main></body></html>")
        defer { _ = loading }
        let window = await onScreen(webView)
        defer { window.orderOut(nil) }
        let heard = Heard()
        PageTranslator.follow(webView) { heard.count += 1 }
        defer { PageTranslator.follow(webView, nil) }
        await fakeTranslate(await PageTranslator.text(in: webView, watching: true), in: webView)
        webView.removeFromSuperview()
        #expect(await visibility(of: webView, becomes: "hidden"))
        heard.count = 0
        _ = try await webView.evaluateJavaScript("document.querySelector('main').insertAdjacentHTML('beforeend', '<p>Un nouvel article arrive en bas.</p>'); 0")
        try await Task.sleep(for: .milliseconds(1500))
        #expect(heard.count == 0)
        window.contentView?.addSubview(webView)
        #expect(await waitFor(5) { heard.count > 0 })
        #expect(await PageTranslator.more(in: webView).pieces == ["Un nouvel article arrive en bas."])
        PageTranslator.restore(in: webView)
    }

    @Test func aLongPageIsTranslatedAllTheWayDownWhatsOnScreenFirst() async throws {
        let paragraphs = (0..<5000).map { "<p>Paragraphe numéro \($0) de la page.</p>" }.joined()
        let (webView, loading) = await page("<html><body style='margin:0'>\(paragraphs)</body></html>")
        defer { _ = loading }
        let first = await PageTranslator.text(in: webView, watching: true)
        #expect(first.pieces.count == PageTranslator.firstPieces)
        #expect(first.pieces.first == "Paragraphe numéro 0 de la page.")
        #expect(first.more == 5000 - PageTranslator.firstPieces)
        await fakeTranslate(first, in: webView)
        // Scrolled to the end: what's on screen there comes next.
        _ = try await webView.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight); 0")
        let bottom = await PageTranslator.more(in: webView, limit: 20)
        #expect(bottom.pieces.count == 20)
        #expect(bottom.pieces.allSatisfy { piece in Int(piece.split(separator: " ")[2]).map { $0 > 4900 } ?? false })
        await fakeTranslate(bottom, in: webView)
        // The rest follows, each piece once.
        var seen = Set(first.pieces + bottom.pieces)
        for _ in 0..<100 {
            let next = await PageTranslator.more(in: webView)
            if next.pieces.isEmpty { break }
            #expect(next.pieces.count <= PageTranslator.roundPieces)
            #expect(seen.isDisjoint(with: next.pieces))
            seen.formUnion(next.pieces)
            await fakeTranslate(next, in: webView)
        }
        #expect(seen.count == 5000)
        PageTranslator.restore(in: webView)
    }

    /// With nothing near the screen left and nothing moved, a round measures about as many pieces as it hands out,
    /// not every piece still waiting: a long page doesn't get slower with each round.
    @Test func aRoundMeasuresOnlyWhatItHandsOut() async throws {
        let paragraphs = (0..<2000).map { "<p>Paragraphe numéro \($0) de la page.</p>" }.joined()
        let (webView, loading) = await page("<html><body style='margin:0'>\(paragraphs)</body></html>")
        defer { _ = loading }
        let first = await PageTranslator.text(in: webView)
        #expect(first.more == 2000 - PageTranslator.firstPieces)
        // Counts the boxes measured in Zigzag's script world.
        _ = try await webView.runOwnScript("""
        window.__measured = 0;
        const box = Element.prototype.getBoundingClientRect;
        Element.prototype.getBoundingClientRect = function () { window.__measured++; return box.call(this); };
        0
        """)
        let next = await PageTranslator.more(in: webView, limit: 10)
        #expect(next.pieces.first == "Paragraphe numéro \(PageTranslator.firstPieces) de la page.")
        #expect(next.pieces.count == 10)
        let measured = try await webView.runOwnScript("window.__measured") as? Int
        #expect((measured ?? .max) <= 40)
    }

    /// Text the layout moves near the screen, with no scroll, still comes first after a round that took everything
    /// near: here what was read above folds away and the end of the page moves up onto the screen.
    @Test func textTheLayoutMovesOnScreenComesFirst() async throws {
        let paragraph = { (index: Int) in "<p>Paragraphe numéro \(index) de la page.</p>" }
        let read = (0..<1500).map(paragraph).joined()
        let below = (1500..<1900).map(paragraph).joined()
        let end = (1900..<2000).map(paragraph).joined()
        let (webView, loading) = await page("""
        <html><body style='margin:0'><div id='read'>\(read)<div style='height:100000px'></div></div>\
        <div style='position:absolute;top:400000px'>\(below)</div>\(end)</body></html>
        """)
        defer { _ = loading }
        let first = await PageTranslator.text(in: webView)
        #expect(first.pieces.last == "Paragraphe numéro 1499 de la page.")
        _ = try await webView.runOwnScript("""
        document.getElementById('read').style.display = 'none';
        await new Promise((done) => { requestAnimationFrame(() => setTimeout(done, 0)); setTimeout(done, 1000); });
        """, asFunction: true)
        let next = await PageTranslator.more(in: webView, limit: 10)
        #expect(next.pieces == (1900..<1910).map { "Paragraphe numéro \($0) de la page." })
        PageTranslator.restore(in: webView)
    }

    @Test func aTranslatedPageStaysTranslatedOnARouteOfItsOwn() async throws {
        let tab = Tab(url: URL(string: "https://example.com/a"), spaceID: UUID())
        let webView = tab.ensureWebView()
        webView.loadHTMLString("<html><body><p>Une page.</p></body></html>", baseURL: URL(string: "https://example.com/a"))
        #expect(await waitFor(5) { !webView.isLoading && webView.url?.path == "/a" })
        tab.isTranslated = true
        _ = try await webView.evaluateJavaScript("history.pushState({}, '', '/b'); 0")
        #expect(await waitFor { tab.url?.path == "/b" })
        #expect(tab.isTranslated)
    }

    @Test func aPageTypedIntoATranslatedTabIsntTakenAsTranslated() {
        // Without this, Translate on the new page took it as translated and only "showed the original".
        let tab = Tab(url: URL(string: "http://127.0.0.1:1/a.html"), spaceID: UUID())
        tab.isTranslated = true
        tab.load(URL(string: "http://127.0.0.1:1/b.html")!)
        #expect(!tab.isTranslated)
    }

    // MARK: Choosing what to translate

    private func text(_ blocks: [[String]]) -> PageTranslator.PageText {
        var pieces: [String] = [], places: [Int] = [], blockTexts: [String] = []
        for (index, block) in blocks.enumerated() {
            for piece in block { pieces.append(piece); places.append(index) }
            blockTexts.append(block.joined(separator: " "))
        }
        return PageTranslator.PageText(pieces: pieces, blocks: places, blockTexts: blockTexts)
    }

    @Test func aPageAllInTheTargetLanguageHasNothingToTranslate() {
        let page = text([["Home"], ["The quick brown fox jumps over the lazy dog, again and again, all afternoon."]])
        #expect(PageTranslator.plan(page, page: Self.english, into: Self.english).isEmpty)
    }

    @Test func shortWordsInThePagesAlphabetGoWithThePage() {
        // "Inicio" alone could be anything: on an English page it's left, on a Spanish one it's translated.
        let page = text([["Inicio"], ["Contacto"]])
        #expect(PageTranslator.plan(page, page: Self.english, into: Self.english).isEmpty)
        let spanish = PageTranslator.plan(page, page: Locale.Language(identifier: "es"), into: Self.english)
        #expect(spanish.first?.pieces == [0, 1])
    }

    @Test func aFewWordsInAnotherScriptAreToldOnTheirOwn() {
        #expect(PageTranslator.blockLanguage("ひらがなとカタカナのニュース", page: Self.english)?.languageCode == .japanese)
        #expect(PageTranslator.blockLanguage("这是一段很短的中文", page: Self.english)?.languageCode == .chinese)
        #expect(PageTranslator.blockLanguage("Новости дня", page: Self.english)?.languageCode == .russian)
    }

    @Test func aPieceGoesWithItsWholeBlock() {
        // A link inside a Chinese paragraph is Chinese, short as it is.
        let page = text([["在这里", "阅读全文", "，然后告诉我们你的想法。我们会认真阅读每一条留言。"], ["Read more about our work and our team on the about page."]])
        let groups = PageTranslator.plan(page, page: Self.english, into: Self.english)
        #expect(groups.count == 1 && groups.first?.pieces == [0, 1, 2])
    }

    @Test func blocksWithoutLettersAreLeftAlone() {
        let page = text([["12:30"], ["→"]])
        #expect(PageTranslator.plan(page, page: Self.chinese, into: Self.english).isEmpty)
    }

    @Test func theLanguageWithTheMostTextComesFirst() {
        let page = text([
            ["这是一个很短的句子。"],
            ["日本語の文章はこちらです。少し長めに書いておきます。もっと長くするためにもう一文を足します。"],
        ])
        let groups = PageTranslator.plan(page, page: Self.english, into: Self.english)
        #expect(groups.map { $0.source.languageCode } == [.japanese, .chinese])
    }

    // MARK: Script variants and downloads (#231)

    private static let traditional = Locale.Language(identifier: "zh-Hant")

    /// Simplified Wikipedia with a Traditional variant menu and notice: one translation, from Simplified.
    @Test func aPagesOwnLanguageInAnotherScriptGoesWithThePage() {
        let page = text([
            ["豫园是建于明朝时期的古典园林，座落于中华人民共和国上海市黄浦区，原上海老城厢东北部，北靠福佑路，东临安仁街。"],
            ["我們支援澳門繁體，選取內容的語言變體。儲存您偏好的中文語言變體，以避免顯示簡繁混雜的內容。"],
        ])
        let groups = PageTranslator.plan(page, page: Self.chinese, into: Self.english)
        #expect(groups.count == 1)
        #expect(groups.first?.source.minimalIdentifier == Self.chinese.minimalIdentifier)
        #expect(groups.first?.pieces == [0, 1])
    }

    /// A site translated from Simplified keeps Simplified on its next page, even if detected as Traditional.
    @Test func aTranslatedSitesNextPageKeepsItsLanguage() {
        #expect(PageTranslator.keeping(Self.chinese, over: Self.traditional) == Self.chinese)
        #expect(PageTranslator.keeping(Self.chinese, over: Locale.Language(identifier: "ja")) == Locale.Language(identifier: "ja"))
        #expect(PageTranslator.keeping(nil, over: Self.traditional) == Self.traditional)
        #expect(PageTranslator.keeping(Self.chinese, over: nil) == nil)
    }

    // MARK: Titles mixing scripts

    /// A Chinese GitHub issue with an English product name in the title, lang="en", and English template headings and replies: reads as English.
    static let chineseIssue = """
    <html lang="en"><body>
    <h1><bdi class="markdown-title">类似Little Arc功能</bdi><span> #246</span></h1>
    <h3>What you're trying to do</h3>
    <p>我的当前默认浏览器已改为zigzag</p>
    <ol><li>运行一个py脚本，里面使用了vectorbt.Portfolio画曲线图</li>
    <li>最后vectorbt.Portfolio.plot().show()时，打开的网页显示在主窗口(增加了一个标签)，而不是弹出桌面小窗口</li></ol>
    <h3>What you'd like</h3>
    <p>当在其他应用需要授权登录的时候，希望弹出一个类似Little Arc的小窗口。这是一个非常实用的功能。</p>
    <p>Thank you for setting Zigzag as the default browser! This is actually already available, it's just not turned on by default.</p>
    </body></html>
    """

    @Test func aChineseTitleNamingAnEnglishProductIsTranslated() async throws {
        let (webView, loading) = await page(Self.chineseIssue)
        defer { _ = loading }
        let text = await PageTranslator.text(in: webView)
        let title = try #require(text.pieces.firstIndex(of: "类似Little Arc功能"))
        let groups = PageTranslator.plan(text, page: Self.english, into: Self.english)
        #expect(groups.count == 1)
        #expect(groups.first?.pieces.contains(title) == true)
        // From Simplified, never a Traditional download just for the title (#231).
        #expect(groups.first?.source.minimalIdentifier == Self.chinese.minimalIdentifier)
        // Into Chinese, the title is skipped; the English is translated.
        let intoChinese = PageTranslator.plan(text, page: Self.english, into: Self.chinese)
        #expect(!intoChinese.flatMap(\.pieces).contains(title))
        #expect(texts(text, intoChinese.first).contains("What you're trying to do"))
    }

    @Test func textMostlyInAnotherScriptIsInALanguageWrittenInIt() {
        // Low-confidence English; the ideographs say Chinese.
        #expect(PageTranslator.blockLanguage("类似Little Arc功能", page: Self.english)?.languageCode == .chinese)
        #expect(PageTranslator.blockLanguage("功能", page: Self.english)?.languageCode == .chinese)
        // On a page in that script it's the page's language and script.
        #expect(PageTranslator.blockLanguage("类似Little Arc功能", page: Self.chinese) == Self.chinese)
        #expect(PageTranslator.blockLanguage("東京", page: Locale.Language(identifier: "ja"))?.languageCode == .japanese)
        // On an English page with Chinese, it matches that Chinese.
        #expect(PageTranslator.blockLanguage("功能", page: Self.english, onPage: [Self.english, Self.chinese]) == Self.chinese)
        // English quoting a Chinese name is English.
        #expect(PageTranslator.blockLanguage("An interview with 张艺谋 about his new film and the city he grew up in", page: Self.english)?.languageCode == .english)
    }

    @Test func scriptsAreToldByTheLanguagesWrittenInThem() {
        let han = Array("功能".unicodeScalars), kana = Array("ニュース".unicodeScalars), cyrillic = Array("Новости".unicodeScalars)
        #expect(PageTranslator.writes(Self.chinese, han) && PageTranslator.writes(Self.traditional, han))
        #expect(PageTranslator.writes(Locale.Language(identifier: "ja"), han + kana))
        #expect(!PageTranslator.writes(Self.chinese, kana) && !PageTranslator.writes(Self.english, han))
        #expect(PageTranslator.writes(Locale.Language(identifier: "ru"), cyrillic))
    }

    private func groups(_ codes: [String]) -> [PageTranslator.Group] {
        codes.enumerated().map { PageTranslator.Group(source: Locale.Language(identifier: $0.element), pieces: [$0.offset]) }
    }

    /// Only the page's own language may trigger a download when asked; language-name menus never do.
    @Test func onlyThePagesOwnLanguageAskedForMayDownload() {
        let planned = groups(["zh-Hans", "nl", "ja", "la"])
        let asked = PageTranslator.runnable(planned, status: [.supported, .supported, .installed, .unsupported], asked: true)
        #expect(asked.groups.map(\.source.minimalIdentifier) == ["zh", "ja"])
        #expect(asked.unsupported.map(\.minimalIdentifier) == ["la"])
        #expect(!asked.offer)
    }

    /// Auto-translation offers missing languages, never downloads them.
    @Test func translatingOnItsOwnNeverDownloads() {
        let planned = groups(["zh-Hant", "ja"])
        let missing = PageTranslator.runnable(planned, status: [.supported, .installed], asked: false)
        #expect(missing.groups.isEmpty && missing.offer)
        let here = PageTranslator.runnable(planned, status: [.installed, .supported], asked: false)
        #expect(here.groups.map(\.source) == [Self.traditional])
        #expect(!here.offer)
    }

    /// A language Apple can't translate is skipped for the next group.
    @Test func anUnsupportedFirstGroupPassesToTheNext() {
        let result = PageTranslator.runnable(groups(["la", "zh-Hans"]), status: [.unsupported, .supported], asked: true)
        #expect(result.groups.map(\.source.minimalIdentifier) == ["zh"])
    }

    // MARK: Pages detection missed (#218)

    /// A Spanish page marked lang="en", under a long English menu that fills the start of its text.
    static let spanishUnderAnEnglishMenu = """
    <html lang="en"><body>
    <nav>\((1...40).map { "<a href=\"/\($0)\">Section number \($0) of the site menu</a>" }.joined(separator: " "))</nav>
    <h1>Un paseo por el casco antiguo de la ciudad</h1>
    <p>Pasamos toda la semana caminando por las calles estrechas del centro, probando la comida de los mercados y
    hablando con la gente del barrio. Cada tarde el sol se ponía detrás de la catedral y las plazas se llenaban de música.</p>
    <p>La próxima vez queremos quedarnos más tiempo y visitar los pueblos de la costa, que todos nos recomendaron.</p>
    <p>Inicio</p><p>Contacto</p>
    </body></html>
    """

    @Test func aPageIsToldByItsParagraphsNotItsMenuOrLangAttribute() async throws {
        let (webView, loading) = await page(Self.spanishUnderAnEnglishMenu)
        defer { _ = loading }
        #expect(await PageTranslator.pageLanguage(of: webView)?.languageCode == .spanish)
    }

    @Test func blocksAreWeighedByHowMuchTheySay() {
        // A Chinese page under a few lines of English: the Chinese, a word a character, says more.
        let blocks = ["Sign in to your account to keep reading this article",
                      "上海是一座充满活力的城市，外滩的夜景非常美丽。我们每天晚上都在江边散步，品尝当地的小吃。",
                      "这座城市有很多博物馆和公园，周末的时候人们喜欢去那里放松。"]
        #expect(PageTranslator.dominantLanguage(ofBlocks: blocks)?.languageCode == .chinese)
        // Too little to tell by.
        #expect(PageTranslator.dominantLanguage(ofBlocks: ["Home", "News"]) == nil)
    }

    @Test func askedForTranslationAPageSeenAsYoursIsReadAgain() {
        // Seen as English (its menu, as it loaded), the page is mostly Spanish: its short words go with it too.
        let page = text([
            ["Inicio"], ["Contacto"],
            ["Pasamos toda la semana caminando por las calles estrechas del centro, probando la comida de los mercados."],
            ["La próxima vez queremos quedarnos más tiempo y visitar los pueblos de la costa, que todos nos recomendaron."],
        ])
        let source = PageTranslator.sourceLanguage(seen: Self.english, text: page, into: Self.english)
        #expect(source?.languageCode == .spanish)
        let groups = PageTranslator.plan(page, page: source, into: Self.english)
        #expect(groups.count == 1 && groups.first?.pieces == [0, 1, 2, 3])
        // Not known at all, the same.
        #expect(PageTranslator.sourceLanguage(seen: nil, text: page, into: Self.english)?.languageCode == .spanish)
        // A language seen as someone else's stands as it is.
        #expect(PageTranslator.sourceLanguage(seen: Self.chinese, text: page, into: Self.english)?.languageCode == .chinese)
    }

    @Test func aPageMostlyInYourLanguageStaysSoWhenForced() {
        // An English page with one Chinese paragraph: just that is translated, its menu left alone (#197).
        let page = text([
            ["Home"],
            ["We spent most of the week walking along the river and eating far too many dumplings in the old town."],
            ["Next time we want to take the train out to the water towns, which everyone told us not to miss at all."],
            ["上海是一座充满活力的城市。"],
        ])
        let source = PageTranslator.sourceLanguage(seen: Self.english, text: page, into: Self.english)
        #expect(source?.languageCode == .english)
        let groups = PageTranslator.plan(page, page: source, into: Self.english)
        #expect(groups.map { $0.source.languageCode } == [.chinese])
        #expect(groups.first?.pieces == [3])
    }

    // MARK: Translate in the menus (#218)

    @Test func theMenuItemSaysTranslateThenShowOriginal() {
        let into = PageTranslator.name(of: PageTranslator.readerLanguage)
        #expect(PageTranslator.menuTitle(translated: false) == String(localized: "Translate to \(into)", comment: "Item in a page's right-click menu and a tab's in the sidebar: translates the page, whatever language it seemed to be in. The language is the one you read, by name, like English."))
        #expect(PageTranslator.menuTitle(translated: true) == String(localized: "Show Original", comment: "Tooltip of the Original action in the site panel."))
    }

    /// The offer asks, as Chrome's does, rather than stating the page's language.
    @Test func theOfferAsksToTranslateFromThePagesLanguage() {
        let dutch = Locale.Language(identifier: "nl")
        let name = PageTranslator.name(of: dutch)
        #expect(PageTranslator.offerTitle(dutch) == String(localized: "Translate this page from \(name)?", comment: "Toast offering to translate a page. The language is its name, like French."))
    }

    /// The offer and the translated note as drawn, light and dark: one line on a narrow page, its buttons inside.
    /// With ZIGZAG_TRANSLATE_SHOTS set to a folder, each is saved there as a PNG.
    @Test func theOfferAndTheTranslatedNoteFitOnOneLine() {
        let dutch = Locale.Language(identifier: "nl")
        let notes: [(String, String, String, Bool)] = [
            ("offer", PageTranslator.offerTitle(dutch), String(localized: "Translate", comment: "Button in the toast that offers to translate a page."), true),
            ("translated", String(localized: "Translated from \(PageTranslator.name(of: dutch))", comment: "Toast after a page is translated. The language is its name, like French."),
             String(localized: "Show Original", comment: "Button in the toast after a page is translated: shows it untranslated again."), false),
        ]
        let folder = ProcessInfo.processInfo.environment["ZIGZAG_TRANSLATE_SHOTS"] ?? ""
        for (name, text, action, offer) in notes {
            for dark in [false, true] {
                let page = FlippedView(frame: NSRect(x: 0, y: 0, width: 640, height: 120))
                page.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                page.wantsLayer = true
                page.layer?.backgroundColor = (dark ? NSColor(white: 0.12, alpha: 1) : NSColor.white).cgColor
                let toast = ToastView()
                toast.label.stringValue = text
                toast.icon.image = Tokens.Symbol.image("translate")
                toast.actionButton.isHidden = false
                toast.actionButton.title = action
                toast.optionsButton.isHidden = !offer
                toast.closeButton.isHidden = false
                let size = toast.size(maxWidth: page.bounds.width - Tokens.Space.x12)
                toast.frame = NSRect(x: round((page.bounds.width - size.width) / 2), y: Tokens.Space.x3, width: size.width, height: size.height)
                page.addSubview(toast)
                toast.layoutSubtreeIfNeeded()
                toast.needsLayout = true
                toast.layout()
                #expect(size.height == ToastView.height, "\(name) wraps")
                #expect(toast.label.frame.maxX <= toast.actionButton.frame.minX + Label.inset + 1, "\(name) runs under its button")
                guard !folder.isEmpty, let rep = page.bitmapImageRepForCachingDisplay(in: page.bounds) else { continue }
                page.cacheDisplay(in: page.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("translate-\(name)-\(dark ? "dark" : "light").png"))
            }
        }
    }

    @Test func thePagesMenuHasTranslateUnderReload() throws {
        let tab = Tab(url: URL(string: "https://example.com/"), spaceID: UUID())
        func menu(_ identifiers: [String]) -> NSMenu {
            let menu = NSMenu()
            for id in identifiers {
                let item = NSMenuItem(title: id, action: nil, keyEquivalent: "")
                item.identifier = NSUserInterfaceItemIdentifier(id)
                menu.addItem(item)
            }
            return menu
        }
        let page = menu(["WKMenuItemIdentifierGoBack", "WKMenuItemIdentifierGoForward", "WKMenuItemIdentifierReload", "WKMenuItemIdentifierInspectElement"])
        BrowserWebView.addTranslate(to: page, for: tab, target: nil, action: #selector(NSText.copy(_:)))
        let index = try #require(page.items.firstIndex { $0.identifier?.rawValue == BrowserWebView.translateItemIdentifier })
        #expect(page.items[index - 1].identifier?.rawValue == "WKMenuItemIdentifierReload")
        #expect(page.items[index].title == PageTranslator.menuTitle(translated: false))
        tab.isTranslated = true
        let translated = menu(["WKMenuItemIdentifierReload"])
        BrowserWebView.addTranslate(to: translated, for: tab, target: nil, action: #selector(NSText.copy(_:)))
        #expect(translated.items.last?.title == PageTranslator.menuTitle(translated: true))
        // A link's or a selection's menu isn't about the page: no Translate there.
        let link = menu(["WKMenuItemIdentifierOpenLink", "WKMenuItemIdentifierCopyLink"])
        BrowserWebView.addTranslate(to: link, for: tab, target: nil, action: #selector(NSText.copy(_:)))
        #expect(link.items.count == 2)
    }

    @Test func theDominantLanguageNeedsEnoughText() {
        #expect(PageTranslator.pageLanguage(blocks: ["Bonjour"], declared: nil) == nil)
        let french = String(repeating: "Nous avons passé la semaine à marcher le long de la rivière. ", count: 4)
        #expect(PageTranslator.pageLanguage(blocks: [french], declared: nil)?.languageCode == .french)
    }

    private final class Run {}

    /// Each tab translates on its own: asking for a second tab's never makes the first's stale, and asking again
    /// for one already translating doesn't start another.
    @Test func eachTabsTranslationRunsOnItsOwn() {
        var runs = TranslationRuns<Int, Run>()
        let first = Run(), second = Run(), again = Run()
        let step1 = runs.begin(first, for: 1)
        #expect(step1)
        let step2 = runs.begin(second, for: 2)
        #expect(step2)
        #expect(runs.isCurrent(first, for: 1) && runs.isCurrent(second, for: 2))
        let step3 = runs.begin(again, for: 1)
        #expect(!step3)
        #expect(runs.run(for: 1) === first)
        // The second finishing leaves the first running.
        let step4 = runs.end(second, for: 2)
        #expect(step4)
        #expect(runs.isCurrent(first, for: 1))
        // Ended once only; a late answer from it changes nothing.
        let step5 = runs.end(second, for: 2)
        #expect(!step5)
        #expect(!runs.isCurrent(second, for: 2))
        let step6 = runs.end(first, for: 1)
        #expect(step6)
        #expect(runs.all.isEmpty)
    }

    /// A translation's toasts show only while its page is the tab you're on.
    @Test func toastsFollowThePageInView() {
        let tab = Run(), other = Run()
        #expect(PageTranslator.isInView(tab, selected: tab))
        #expect(!PageTranslator.isInView(tab, selected: other))
    }

    /// A long page goes in small requests, on-screen text first, so each comes back well inside the limit (#465).
    @Test func aLongPageIsTranslatedInSmallBatchesOnScreenFirst() {
        let pieces = (0..<100).map { "Paragraphe numéro \($0)." }
        let batches = PageTranslator.batches(Array(0..<100), pieces: pieces, shown: [40, 41, 42], maxPieces: 24, maxCharacters: 10_000)
        #expect(batches.first?.prefix(3) == [40, 41, 42])
        #expect(batches.allSatisfy { $0.count <= 24 })
        #expect(batches.flatMap { $0 }.sorted() == Array(0..<100))
        // The rest follows in page order.
        #expect(Array(batches.flatMap { $0 }.dropFirst(3).prefix(3)) == [0, 1, 2])
        // Long paragraphs cut a request short by characters; one longer than the cap still goes, alone.
        let long = [String(repeating: "a", count: 1500), String(repeating: "b", count: 1500), String(repeating: "c", count: 5000), "d"]
        #expect(PageTranslator.batches([0, 1, 2, 3], pieces: long, maxPieces: 24, maxCharacters: 2400) == [[0], [1], [2], [3]])
        // Places past the page's text are skipped.
        #expect(PageTranslator.batches([0, 9], pieces: ["x"]) == [[0]])
    }

    /// The limit is on going quiet: each batch that comes back starts it again, so a page that keeps coming back
    /// keeps going (#465).
    @Test func theTimeLimitRunsFromTheLastBatch() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(PageTranslator.waitLeft(lastProgress: start, now: start.addingTimeInterval(10), limit: 45) == 35)
        #expect(PageTranslator.waitLeft(lastProgress: start, now: start.addingTimeInterval(45), limit: 45) == nil)
        // Two minutes in, with a batch back 5 seconds ago, it waits on.
        let recent = start.addingTimeInterval(115)
        #expect(PageTranslator.waitLeft(lastProgress: recent, now: start.addingTimeInterval(120), limit: 45) == 40)
        #expect(PageTranslator.percent(0) == 0)
        #expect(PageTranslator.percent(0.426) == 42)
        #expect(PageTranslator.percent(1) == 99)
    }

    /// Reading the page marks what's on screen, so it's translated first.
    @Test func theTextOnScreenIsMarked() async {
        let (webView, loading) = await page("<html><body style='margin:0'><p>En haut de la page.</p><div style='height:3000px'></div><p>Tout en bas de la page.</p></body></html>")
        defer { _ = loading }
        let text = await PageTranslator.text(in: webView)
        #expect(text.pieces == ["En haut de la page.", "Tout en bas de la page."])
        #expect(text.shown == [0])
    }
}

/// Page language from its text and declared lang, and which page an offer belongs to.
struct PageLanguageChoiceTests {
    /// An English article about Shanghai with an infobox of short Chinese names.
    static let englishWithChineseNames = [
        "Shanghai is a direct-administered municipality and the most populous urban area in China.",
        "上海市，简称沪，是中华人民共和国直辖市之一",
        "上海直辖市人民政府位于黄浦区人民大道",
        "沪申海上上海滩外滩陆家嘴浦东新区",
        "The city is located on the southern estuary of the Yangtze River.",
    ]

    @Test func anEnglishPageQuotingChineseStaysEnglish() {
        // By character weight alone the Chinese names dominate, but the mix isn't read as Chinese with confidence.
        #expect(PageTranslator.pageLanguage(blocks: Self.englishWithChineseNames, declared: nil)?.languageCode != .chinese)
        // Declared English with enough English text: English.
        #expect(PageTranslator.pageLanguage(blocks: Self.englishWithChineseNames, declared: "en")?.languageCode == .english)
        #expect(PageTranslator.pageLanguage(blocks: Self.englishWithChineseNames, declared: "en-GB")?.languageCode == .english)
    }

    @Test func textClearlyInAnotherLanguageOverridesWhatThePageSays() {
        // #218: a Spanish page whose template says lang="en".
        let spanish = ["Pasamos toda la semana caminando por las calles estrechas del centro, probando la comida de los mercados.",
                       "La próxima vez queremos quedarnos más tiempo y visitar los pueblos de la costa, que todos nos recomendaron."]
        #expect(PageTranslator.pageLanguage(blocks: spanish, declared: "en")?.languageCode == .spanish)
        #expect(PageTranslator.pageLanguage(blocks: spanish, declared: "es")?.languageCode == .spanish)
        // Too little text: what the page says, marked as not enough, so it's checked again after drawing.
        #expect(PageTranslator.reading(blocks: ["Inicio", "Contacto"], declared: "es") == .init(language: Locale.Language(identifier: "es"), enough: false))
        #expect(PageTranslator.reading(blocks: ["Inicio", "Contacto"], declared: nil) == .init(language: nil, enough: false))
    }

    @Test func aLangThatNamesNoLanguageIsIgnored() {
        #expect(PageTranslator.language(declared: "zh-Hans-CN")?.languageCode == .chinese)
        #expect(PageTranslator.language(declared: " EN_us ")?.languageCode == .english)
        for none in ["", "und", "mul", "zxx", "x-klingon", "1234", "english"] {
            #expect(PageTranslator.language(declared: none) == nil, "\(none)")
        }
    }

    /// Legacy codes (iw, in, ji, no) map to the recognizer's codes so lang agrees with the text.
    @Test func anOldLanguageCodeReadsAsTheNewOne() {
        #expect(PageTranslator.language(declared: "iw")?.languageCode?.identifier == "he")
        #expect(PageTranslator.language(declared: "iw-IL")?.region?.identifier == "IL")
        #expect(PageTranslator.language(declared: "in")?.languageCode?.identifier == "id")
        #expect(PageTranslator.language(declared: "JI")?.languageCode?.identifier == "yi")
        #expect(PageTranslator.language(declared: "no_NO")?.languageCode?.identifier == "nb")
        #expect(PageTranslator.language(declared: "nn")?.languageCode?.identifier == "nn")
        // Hebrew marked "iw" with enough Hebrew text reads as Hebrew, like "he".
        let hebrew = Array(repeating: "שלום לכולם, זהו עמוד בעברית שמספר על מזג האוויר ועל החדשות של היום בעיר.", count: 2)
        let english = Array(repeating: "Hello everyone, this page tells you about the weather and the news of the day in town.", count: 3)
        #expect(PageTranslator.pageLanguage(blocks: hebrew + english, declared: "he")?.languageCode?.identifier == "he")
        #expect(PageTranslator.pageLanguage(blocks: hebrew + english, declared: "iw")?.languageCode?.identifier == "he")
    }

    @Test func anOfferIsForItsOwnPage() {
        let page = URL(string: "https://zh.wikipedia.org/wiki/%E4%B8%8A%E6%B5%B7%E5%B8%82")!
        #expect(PageTranslator.offerStands(offeredFor: page, now: page, foreign: true, translated: false))
        // A fragment jump is the same page.
        #expect(PageTranslator.offerStands(offeredFor: page, now: URL(string: page.absoluteString + "#history")!, foreign: true, translated: false))
        // Another page, one detected as your language, or one translated: the offer goes.
        #expect(!PageTranslator.offerStands(offeredFor: page, now: URL(string: "https://en.wikipedia.org/wiki/Shanghai")!, foreign: true, translated: false))
        #expect(!PageTranslator.offerStands(offeredFor: page, now: page, foreign: false, translated: false))
        #expect(!PageTranslator.offerStands(offeredFor: page, now: page, foreign: true, translated: true))
        #expect(!PageTranslator.offerStands(offeredFor: nil, now: page, foreign: true, translated: false))
    }

    @Test func onlyASitesPageIsReadForItsLanguage() {
        #expect(PageTranslator.readsLanguage(of: URL(string: "https://en.wikipedia.org/wiki/Shanghai"), errorPage: false))
        #expect(PageTranslator.readsLanguage(of: URL(fileURLWithPath: "/tmp/notes.html"), errorPage: false))
        // Zigzag pages (History, Settings) are never offered.
        #expect(!PageTranslator.readsLanguage(of: URL(string: "zigzag://history"), errorPage: false))
        #expect(!PageTranslator.readsLanguage(of: URL(string: "zigzag://settings/general"), errorPage: false))
        #expect(!PageTranslator.readsLanguage(of: URL(string: "about:blank"), errorPage: false))
        #expect(!PageTranslator.readsLanguage(of: nil, errorPage: false))
        // Error pages are in your language.
        #expect(!PageTranslator.readsLanguage(of: URL(string: "https://expired.badssl.com"), errorPage: true))
    }

    @Test func aLanguageNotDownloadedIsNamedWhenTranslatingFails() {
        // The download sheet closed without downloading French: say so, not "try again".
        let french = Locale.Language(identifier: "fr")
        let missing = PageTranslator.failureMessage(notDownloaded: french)
        #expect(missing.contains(PageTranslator.name(of: french)))
        #expect(missing != PageTranslator.failureMessage(notDownloaded: nil))
        #expect(PageTranslator.failureMessage(notDownloaded: nil) == String(localized: "Couldn’t translate this page. Try again in a moment.", comment: "Toast when translating a page fails."))
    }

    // MARK: Always and Never

    private func withChoices(_ body: (PageTranslator.Choices) throws -> Void) rethrows {
        let name = "PageTranslatorTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        try body(PageTranslator.Choices(defaults: defaults))
    }

    @Test func alwaysAndNeverDecideWhatHappensOnTheirOwn() {
        withChoices { choices in
            let french = Locale.Language(identifier: "fr-FR")
            @MainActor func automatic(site: String = "lemonde.fr", translatedHere: Bool = false, neverHere: Set<String> = [],
                           offers: Bool = true, declined: Bool = false) -> PageTranslator.Automatic {
                choices.automatic(language: french, site: site, translatedHere: translatedHere, neverHere: neverHere, offers: offers, declined: declined)
            }
            // Nothing chosen: offered on each page until closed for the site, and not at all with the offer off.
            #expect(automatic() == .offer)
            #expect(automatic(declined: true) == .nothing)
            #expect(automatic(offers: false) == .nothing)
            // Always French translates on every site, by language code, even with the offer off.
            choices.setAlways(true, "fr")
            #expect(automatic(offers: false) == .translate)
            #expect(automatic(site: "liberation.fr", declined: true) == .translate)
            // Never French replaces Always French.
            choices.setNever(true, "fr")
            #expect(choices.alwaysLanguages.isEmpty)
            #expect(automatic() == .nothing)
            choices.setAlways(true, "fr")
            #expect(choices.neverLanguages.isEmpty)
            // Never This Site beats Always, whether kept or only for a private window.
            choices.setNeverSite(true, "lemonde.fr", isPrivate: false)
            #expect(automatic() == .nothing)
            #expect(automatic(site: "liberation.fr") == .translate)
            #expect(automatic(site: "liberation.fr", neverHere: ["liberation.fr"]) == .nothing)
            // A site translated a moment ago keeps translating as you browse it, unless it's a Never site.
            #expect(automatic(site: "liberation.fr", translatedHere: true, offers: false) == .translate)
            #expect(automatic(translatedHere: true) == .nothing)
        }
    }

    @Test func theAddressBarButtonSaysATranslationIsRunning() {
        let address = AddressView()
        address.setTranslation(available: true, translated: false, translating: true)
        #expect(!address.translateButton.isSelected)
        #expect(address.translateButton.toolTip == String(localized: "Translating Page…", comment: "Tooltip of the address bar's translate button while the page is being translated."))
        address.setTranslation(available: true, translated: true)
        #expect(address.translateButton.isSelected)
        #expect(address.translateButton.tint == Tokens.Color.icon)
    }

    @Test func aPageLoadedAgainIsNoLongerTranslated() throws {
        let tab = Tab(url: URL(string: "http://127.0.0.1:1/a.html"), spaceID: UUID())
        _ = tab.ensureWebView()
        tab.isTranslated = true
        tab.webView(try #require(tab.webView), didCommit: nil)
        #expect(!tab.isTranslated)
    }

    @Test func aTranslationIsRememberedForItsLanguagesOnly() {
        let memory = TranslationMemory()
        let french = Locale.Language(identifier: "fr"), dutch = Locale.Language(identifier: "nl"), english = Locale.Language(identifier: "en")
        memory[.init("Aide", from: french, to: english)] = "Help"
        #expect(memory[.init("Aide", from: french, to: english)] == "Help")
        #expect(memory[.init("Aide", from: dutch, to: english)] == nil)
    }

    /// A Never chosen while a site was translated this session wins at once: the site, or every site translated from
    /// that language, no longer translates its next page on its own.
    @Test func aNeverChoiceStopsASiteTranslatedThisSession() {
        withChoices { choices in
            let french = Locale.Language(identifier: "fr-FR"), german = Locale.Language(identifier: "de")
            let sites: [String: Locale.Language] = ["lemonde.fr": french, "liberation.fr": french, "spiegel.de": german]
            @MainActor func automatic(_ site: String, _ translated: [String: Locale.Language]) -> PageTranslator.Automatic {
                choices.automatic(language: translated[site] ?? french, site: site, translatedHere: translated[site] != nil,
                                  offers: true, declined: true)
            }
            #expect(automatic("lemonde.fr", sites) == .translate)
            // Never This Site, from another tab of the site: only that site stops.
            choices.setNeverSite(true, "lemonde.fr", isPrivate: false)
            let afterSite = PageTranslator.translated(sites, neverSite: "lemonde.fr")
            #expect(afterSite.keys.sorted() == ["liberation.fr", "spiegel.de"])
            #expect(automatic("lemonde.fr", afterSite) == .nothing)
            #expect(automatic("liberation.fr", afterSite) == .translate)
            // Never French: every site translated from French stops, German ones go on.
            choices.setNever(true, "fr")
            let afterLanguage = PageTranslator.translated(afterSite, neverLanguage: "fr")
            #expect(afterLanguage.keys.sorted() == ["spiegel.de"])
            #expect(automatic("liberation.fr", afterLanguage) == .nothing)
            #expect(choices.automatic(language: german, site: "spiegel.de", translatedHere: afterLanguage["spiegel.de"] != nil,
                                      offers: true, declined: true) == .translate)
        }
    }

    /// A Never chosen in one window, or in Settings, holds in a window that still counts the site as translated.
    @Test func aNeverChoiceBeatsASiteTranslatedInAnotherWindow() {
        withChoices { choices in
            let french = Locale.Language(identifier: "fr-FR")
            @MainActor func automatic(_ site: String = "lemonde.fr") -> PageTranslator.Automatic {
                choices.automatic(language: french, site: site, translatedHere: true, offers: true, declined: true)
            }
            #expect(automatic() == .translate)
            choices.setNeverSite(true, "lemonde.fr", isPrivate: false)
            #expect(automatic() == .nothing)
            #expect(automatic("liberation.fr") == .translate)
            choices.setNever(true, "fr")
            #expect(automatic("liberation.fr") == .nothing)
        }
    }

    @Test func aPrivateWindowKeepsNoSites() {
        withChoices { choices in
            #expect(!choices.setNeverSite(true, "lemonde.fr", isPrivate: true))
            #expect(choices.neverSites.isEmpty)
            #expect(choices.defaults.object(forKey: "TranslateNeverSites") == nil)
            // What was chosen in a normal window still counts there.
            #expect(choices.setNeverSite(true, "lemonde.fr", isPrivate: false))
            #expect(!choices.setNeverSite(false, "lemonde.fr", isPrivate: true))
            #expect(choices.neverSites == ["lemonde.fr"])
            #expect(choices.automatic(language: Locale.Language(identifier: "fr"), site: "lemonde.fr", translatedHere: false,
                                      offers: true, declined: false) == .nothing)
        }
    }

    @Test func settingsListsTheChoicesAndRemovesOne() {
        withChoices { choices in
            let names = ["fr": "French", "de": "German", "ja": "Japanese", "es": "Spanish"]
            choices.setAlways(true, "ja")
            choices.setAlways(true, "fr")
            choices.setNever(true, "es")
            choices.setNever(true, "de")
            choices.setNeverSite(true, "lemonde.fr", isPrivate: false)
            let listed = choices.entries { names[$0] ?? $0 }
            #expect(listed.always == [.always("fr"), .always("ja")])
            #expect(listed.never == [.neverLanguage("de"), .neverLanguage("es"), .neverSite("lemonde.fr")])
            choices.remove(.always("fr"))
            choices.remove(.neverSite("lemonde.fr"))
            let after = choices.entries { names[$0] ?? $0 }
            #expect(after.always == [.always("ja")])
            #expect(after.never == [.neverLanguage("de"), .neverLanguage("es")])
            #expect(choices.defaults.object(forKey: "TranslateNeverSites") == nil)
            // Kept in the existing setting, so Always choices made before this still show.
            #expect(choices.defaults.stringArray(forKey: "TranslateAlways") == ["ja"])
        }
    }
}

extension PageTranslatorTests {
    /// A page in a language or on a site set to Never gets no translate button; a translated one keeps it.
    @Test func neverHidesTheTranslateButton() {
        #expect(PageTranslator.offersButton(foreign: true, translated: false, never: false))
        #expect(!PageTranslator.offersButton(foreign: true, translated: false, never: true))
        #expect(PageTranslator.offersButton(foreign: true, translated: true, never: true))
        #expect(!PageTranslator.offersButton(foreign: false, translated: false, never: false))
    }
}

extension PageTranslatorTests {
    /// Every Always or Never choice says it changed, so each window's translate button and Settings › Translation
    /// follow one made anywhere.
    @MainActor @Test func everyChoiceSaysItChanged() {
        let name = "PageTranslatorTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        let choices = PageTranslator.Choices(defaults: defaults)
        var heard = 0
        let token = PageTranslator.choicesChanged.observe { heard += 1 }
        defer { token.cancel() }
        choices.setNever(true, "fr")
        #expect(heard > 0)
        heard = 0
        choices.setNeverSite(true, "lemonde.fr", isPrivate: false)
        #expect(heard > 0)
        heard = 0
        choices.remove(.neverSite("lemonde.fr"))
        #expect(heard > 0)
        heard = 0
        choices.setAlways(true, "ja")
        #expect(heard > 0)
    }
}

/// What a page is read as for the translate offer: English pages, however they're marked or whatever else they show,
/// are English, and a language list or a few odd lines never make a page Hindi or Marathi.
extension PageTranslatorTests {
    private func language(_ html: String) async -> Locale.Language? {
        let (webView, loading) = await page(html)
        defer { _ = loading }
        return await PageTranslator.pageLanguage(of: webView)
    }

    private static let article = """
    <h1>Release notes for the spring update</h1>
    <p>This update makes opening tabs faster and fixes a crash that could happen when a window was closed while a page was still loading.</p>
    <p>Thanks to everyone who sent in reports. If something still looks wrong, open an issue and tell us what you were doing when it happened.</p>
    """

    /// A site's language picker, each language in its own script, in a plain div rather than a nav or footer.
    private static let indicPicker = "<div>हिंदी मराठी বাংলা தமிழ் తెలుగు ಕನ್ನಡ മലയാളം ગુજરાતી ਪੰਜਾਬੀ ଓଡ଼ିଆ অসমীয়া नेपाली संस्कृतम्</div>"

    @Test func anEnglishPageMarkedEnINIsEnglish() async {
        #expect(await language("<html lang=\"en-IN\"><body>\(Self.article)</body></html>")?.languageCode == .english)
        #expect(PageTranslator.language(declared: "en-IN")?.languageCode == .english)
    }

    @Test func anEnglishPageWithNoLangIsEnglish() async {
        #expect(await language("<html><body>\(Self.article)</body></html>")?.languageCode == .english)
    }

    @Test func anEnglishPageWithAFewHindiAndChineseWordsIsEnglish() async {
        let html = """
        <html><body>\(Self.article)<p>Namaste and 你好 to our readers: <span>नमस्ते</span>, thanks for reading.</p>
        <p>हिन्दी में पढ़ें</p><p>阅读中文版</p></body></html>
        """
        #expect(await language(html)?.languageCode == .english)
    }

    @Test func aWrongLangOnAnEnglishPageIsNotBelieved() async {
        for lang in ["hi", "hi-IN", "IN", "in", "mr"] {
            #expect(await language("<html lang=\"\(lang)\"><body>\(Self.article)</body></html>")?.languageCode == .english, "\(lang)")
        }
    }

    @Test func aChinesePageOfEnglishPostsIsEnglish() async {
        let html = """
        <html lang="zh-CN"><body><nav>首页 最新 热门 类别</nav>
        <div>回复</div><div>3 天前</div>\(Self.article)<div>分享</div><div>书签</div></body></html>
        """
        #expect(await language(html)?.languageCode == .english)
    }

    @Test func aLanguagePickerOnAShortEnglishPageIsNotHindi() async {
        let html = "<html><body><h1>Sign in</h1><p>Use your account to keep reading.</p><p>Choose your language</p>\(Self.indicPicker)</body></html>"
        let seen = await language(html)
        #expect(seen == nil || seen?.languageCode == .english, "\(String(describing: seen))")
    }

    @Test func aLanguagePickerNamesNoLanguage() {
        let picker = "हिंदी मराठी বাংলা தமிழ் తెలుగు ಕನ್ನಡ മലയാളം ગુજરાતી ਪੰਜਾਬੀ ଓଡ଼ିଆ অসমীয়া नेपाली संस्कृतम्"
        #expect(PageTranslator.pageLanguage(blocks: [picker, picker], declared: nil) == nil)
        let english = "Use your account to keep reading the articles you saved and the newsletters you follow, on any device."
        #expect(PageTranslator.pageLanguage(blocks: [picker, picker, english, english], declared: nil)?.languageCode == .english)
        #expect(PageTranslator.pageLanguage(blocks: [String(repeating: picker + " ", count: 3)], declared: nil) == nil)
    }

    @Test func shortLinesTheRecognizerGuessesAtDontDecide() {
        // Place names read as Indonesian at about half confidence; the English around them is the page.
        let blocks = ["Mumbai Delhi Bangalore Chennai Kolkata Hyderabad Pune",
                      "Mumbai Delhi Bangalore Chennai Kolkata Hyderabad Pune",
                      "ok ok ok lol lmao haha yes yes yes yes",
                      "Our offices are open on weekdays."]
        #expect(PageTranslator.pageLanguage(blocks: blocks, declared: nil)?.languageCode != .indonesian)
    }

    @Test func aPageInAnyOfYourLanguagesIsntForeign() {
        let readers = ["zh-Hans-CN", "en-US"].map { Locale.Language(identifier: $0) }
        #expect(!PageTranslator.isForeign(Locale.Language(identifier: "en"), readers: readers, always: []))
        #expect(!PageTranslator.isForeign(Locale.Language(identifier: "en-IN"), readers: readers, always: []))
        #expect(!PageTranslator.isForeign(Locale.Language(identifier: "zh-Hant"), readers: readers, always: []))
        #expect(PageTranslator.isForeign(Locale.Language(identifier: "hi"), readers: readers, always: []))
        #expect(PageTranslator.isForeign(Locale.Language(identifier: "en"), readers: [Locale.Language(identifier: "zh-Hans")], always: []))
        // Always Translate English still translates it.
        #expect(PageTranslator.isForeign(Locale.Language(identifier: "en"), readers: readers, always: ["en"]))
    }

    /// A web app's console: a sidebar, toolbars and buttons of short English labels and one short line, no prose.
    /// Each toolbar's labels run together into one line the recognizer reads as Slovak or Dutch.
    private static let consoleApp = """
    <div class="toolbar"><span>Schema</span> <span>Overview</span> <span>Reset</span> <span>Settings</span></div>
    <div class="toolbar"><span>Telemetry</span> <span>Overview</span> <span>Query</span> <span>Operations</span> <span>Zones</span></div>
    <div class="toolbar"><span>Zones</span> <span>Telemetry</span> <span>Data</span> <span>Overview</span></div>
    <div class="toolbar"><span>Zones</span> <span>Delete</span> <span>Alerts</span> <span>Security Roles</span></div>
    <div class="app"><div class="sidebar"><div>CloudKit Database</div><div>iCloud.com.example.notes</div>
    <div>Development</div><div>Production</div><div>Data</div><div>Records</div><div>Zones</div><div>Indexes</div>
    <div>Schema</div><div>Record Types</div><div>Subscription Types</div><div>Security Roles</div><div>Telemetry</div>
    <div>Usage</div><div>Logs</div><div>Alerts</div><div>Tokens &amp; Keys</div><div>Sharing Fallbacks</div></div>
    <div class="main"><div>Records</div><div>Database</div><div>Private Database</div><div>Zone</div><div>_defaultZone</div>
    <div>Record Type</div><div>Users</div><div>Query Records</div><div>Query records to get started.</div>
    <div>Filter</div><div>Sort</div><div>Add Record</div><div>Edit Indexes</div><div>Act as iCloud</div></div></div>
    """

    private static let dutchArticle = """
    <h1>Een wandeling door de oude binnenstad</h1>
    <p>We hebben de hele week door de smalle straatjes van het centrum gelopen, op de markten gegeten en met de mensen uit de buurt gepraat.</p>
    <p>De volgende keer willen we langer blijven en de dorpen aan de kust bezoeken, die iedereen ons had aangeraden.</p>
    """

    @Test func aWebAppWithShortEnglishLabelsIsntAnotherLanguage() async {
        for open in ["<html>", "<html lang=\"en-US\">"] {
            let seen = await language("\(open)<body>\(Self.consoleApp)</body></html>")
            #expect(seen == nil || seen?.languageCode == .english, "\(open) \(String(describing: seen))")
        }
    }

    @Test func aDutchPageMarkedNlIsDutch() async {
        #expect(await language("<html lang=\"nl\"><body>\(Self.dutchArticle)</body></html>")?.languageCode?.identifier == "nl")
        // Too little text to tell by: what the page says it's in stands.
        #expect(await language("<html lang=\"nl-NL\"><body><p>Inloggen</p><p>Zoeken</p></body></html>")?.languageCode?.identifier == "nl")
    }

    @Test func aDutchPageWithNoLangIsDutch() async {
        #expect(await language("<html><body>\(Self.dutchArticle)</body></html>")?.languageCode?.identifier == "nl")
    }

    @Test func aLanguageSaidOutsideLangCounts() async {
        let meta = "<html><head><meta http-equiv=\"content-language\" content=\"nl\"></head><body><p>Inloggen</p></body></html>"
        #expect(await language(meta)?.languageCode?.identifier == "nl")
        // The server's Content-Language, used when the page itself says nothing; a list of several names none.
        let (webView, loading) = await page("<html><body><p>Inloggen</p></body></html>")
        defer { _ = loading }
        #expect(await PageTranslator.pageLanguage(of: webView, header: "nl")?.languageCode?.identifier == "nl")
        #expect(await PageTranslator.pageLanguage(of: webView, header: "nl, en") == nil)
    }

    @Test func anEnglishPageIsOfferedToAChineseReaderOnly() async throws {
        let seen = try #require(await language("<html lang=\"en\"><body>\(Self.article)</body></html>"))
        #expect(seen.languageCode == .english)
        #expect(PageTranslator.isForeign(seen, readers: [Locale.Language(identifier: "zh-Hans")], always: []))
        #expect(!PageTranslator.isForeign(seen, readers: ["zh-Hans", "en-US"].map { Locale.Language(identifier: $0) }, always: []))
    }

    @Test func aLanguageMustBeWrittenInTheTextsScript() {
        #expect(PageTranslator.fits(Locale.Language(identifier: "hi"), "हिन्दी में पढ़ें और सुनें"))
        #expect(!PageTranslator.fits(Locale.Language(identifier: "mr"), "हिंदी मराठी বাংলা தமிழ் తెలుగు ಕನ್ನಡ മലയാളം"))
        #expect(!PageTranslator.fits(Locale.Language(identifier: "hi"), "Read this page in Hindi"))
        #expect(PageTranslator.fits(Locale.Language(identifier: "en"), "Read this in Hindi: हिन्दी"))
        #expect(PageTranslator.fits(Locale.Language(identifier: "ja"), "東京の天気はとても良いです"))
        #expect(PageTranslator.fits(Locale.Language(identifier: "zh-Hans"), "上海是一座城市"))
    }
}

/// Translation in a window: what happens on its own, and what the toasts say.
extension PageTranslatorTests {
    private static let dutchPage = "<html lang=\"nl\"><body>\(dutchArticle)</body></html>"

    /// A page long enough for its translation to take a while: 24 paragraphs to a request, a moment apart.
    private static func longDutchPage(_ paragraphs: Int) -> String {
        let text = (0..<paragraphs).map { "<p>Dit is alinea \($0) van een lange pagina over de oude binnenstad en haar markten.</p>" }
        return "<html lang=\"nl\"><body>\(text.joined())</body></html>"
    }

    private func toast(in controller: BrowserWindowController) -> ToastView? {
        controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing }
    }

    /// Another message, with its Undo.
    private func showUndo(in controller: BrowserWindowController) {
        Toast.show("Closed", action: ("Undo", {}), duration: 30, in: controller)
    }

    private func showsUndo(_ controller: BrowserWindowController) -> Bool { toast(in: controller)?.label.stringValue == "Closed" }
    // Waits of their own: beside one inside #expect in the same test, the compiler can take the one's closure for the other's.
    private func staysUntranslated(_ tab: Tab) async -> Bool { !(await waitFor(1) { tab.isTranslated }) }
    private func staysQuiet(_ controller: BrowserWindowController) async -> Bool { !(await waitFor(0.5) { toast(in: controller) != nil }) }
    private func undoStays(in controller: BrowserWindowController) async -> Bool { !(await waitFor(0.5) { !showsUndo(controller) }) }
    private func toastStays(_ symbol: String, in controller: BrowserWindowController) async -> Bool {
        !(await waitFor(0.5) { toast(in: controller)?.symbol != symbol })
    }

    /// "Translating…" is up: the one translation toast with no button.
    private func saysTranslating(_ controller: BrowserWindowController) -> Bool {
        toast(in: controller).map { $0.symbol == "translate" && $0.actionButton.isHidden } ?? false
    }

    /// A window with an empty tab in front, and a server with `pages` by path. Translation is faked and into English,
    /// with only the languages in `always` set to Always Translate.
    private func inWindow(always: [String] = [], offers: Bool = true, pages: [String: String],
                          _ body: (BrowserWindowController, TabManager, Tab, URL) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let keys = ["TranslateInto", "TranslateOffers", "TranslateAlways", "TranslateNever", "TranslateNeverSites"]
        let saved = keys.map { (key: $0, value: defaults.object(forKey: $0)) }
        let library = Library.shared.snapshot, faked = PageTranslator.fakesTranslation
        let languages = PageTranslator.debugPreferredLanguages
        defer {
            for (key, value) in saved { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
            PageTranslator.fakesTranslation = faked
            PageTranslator.debugPreferredLanguages = languages
            Library.shared.restore(library)
        }
        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set("en", forKey: "TranslateInto")
        defaults.set(offers, forKey: "TranslateOffers")
        defaults.set(always, forKey: "TranslateAlways")
        PageTranslator.fakesTranslation = true
        // This reader knows only the target language, even on Macs that list Dutch.
        PageTranslator.debugPreferredLanguages = []
        let server = try LocalPageServer { _, path in
            path == "/slow" ? LocalPageServer.Reply(delay: 60)
                : pages[path].map { LocalPageServer.Reply.html($0) } ?? LocalPageServer.Reply(status: "404 Not Found")
        }
        defer { server.stop() }
        let address = try await server.start()
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let front = Tab(url: nil, title: "Front", spaceID: space)
        manager.adopt([front], in: space)
        manager.select(front)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        try await body(controller, manager, front, address)
    }

    /// A page that loaded in the background is offered when you go to its tab: once, until another page is in it.
    @Test func aPageLoadedInTheBackgroundIsOfferedWhenYouGoToIt() async throws {
        try await inWindow(pages: ["/nl": Self.dutchPage]) { controller, manager, front, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"), select: false)
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            #expect(toast(in: controller) == nil)
            manager.select(tab)
            #expect(await waitFor { Toast.owner(in: controller) === tab })
            manager.select(front)
            #expect(toast(in: controller) == nil)
            manager.select(tab)
            #expect(await staysQuiet(controller))
            manager.select(front)
            tab.reload()
            #expect(await waitFor(10) { tab.translationOffer == .due })
            manager.select(tab)
            #expect(await waitFor { Toast.owner(in: controller) === tab })
        }
    }

    /// Undo stays up when you go to a page still to be offered, or one loads in front of you: the offer comes once
    /// Undo has gone.
    @Test func anOfferWaitsUntilAnotherToastHasGone() async throws {
        try await inWindow(pages: ["/nl": Self.dutchPage]) { controller, manager, _, address in
            let page = address.appendingPathComponent("nl")
            let behind = manager.newTab(url: page, select: false)
            #expect(await waitFor(10) { behind.foreignLanguage != nil })
            showUndo(in: controller)
            manager.select(behind)
            #expect(await undoStays(in: controller))
            Toast.hide(in: controller)
            #expect(await waitFor(10) { Toast.owner(in: controller) === behind })
            showUndo(in: controller)
            let opened = manager.newTab(url: page)
            #expect(await waitFor(10) { opened.foreignLanguage != nil })
            #expect(showsUndo(controller))
            Toast.hide(in: controller)
            #expect(await waitFor(10) { Toast.owner(in: controller) === opened })
        }
    }

    /// Tabs closed onto a page still to be offered: "Closed 2 tabs" has its time, and the offer isn't lost under it.
    @Test func closingTabsOntoAnotherPageOffersItAfterUndo() async throws {
        try await inWindow(pages: ["/nl": Self.dutchPage]) { controller, manager, front, address in
            let page = address.appendingPathComponent("nl")
            let tab = manager.newTab(url: page, select: false), other = manager.newTab(url: page, select: false)
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            controller.closeManyWithUndoToast([front, other])
            #expect(manager.selectedTab === tab)
            #expect(await toastStays("xmark.circle", in: controller))
            Toast.hide(in: controller)
            #expect(await waitFor(10) { Toast.owner(in: controller) === tab })
        }
    }

    /// The page of a split you weren't in is offered as you go to it.
    @Test func theOtherPageOfASplitIsOfferedWhenYouGoToIt() async throws {
        try await inWindow(pages: ["/nl": Self.dutchPage]) { controller, manager, front, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"), select: false)
            manager.makeSplit(front, with: tab)
            manager.select(front)
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            #expect(toast(in: controller) == nil)
            manager.select(tab)
            #expect(await waitFor { Toast.owner(in: controller) === tab })
        }
    }

    /// With Always Translate it's translated as you go to it, at once also with Undo up, which stays. Show Original
    /// stays when you leave and come back.
    @Test func aPageLoadedInTheBackgroundIsTranslatedWhenYouGoToIt() async throws {
        try await inWindow(always: ["nl"], pages: ["/nl": Self.dutchPage]) { controller, manager, front, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"), select: false)
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            #expect(!tab.isTranslated)
            showUndo(in: controller)
            manager.select(tab)
            #expect(await waitFor(10) { tab.isTranslated })
            #expect(showsUndo(controller))
            controller.translatePage()
            #expect(!tab.isTranslated)
            manager.select(front)
            manager.select(tab)
            #expect(await staysUntranslated(tab))
        }
    }

    /// A link followed just as its page is being read: what was read is of the page before, so the new one isn't
    /// taken as translated, and it's translated on its own.
    @Test func aPageArrivingWhileOneIsReadIsntTakenAsTranslated() async throws {
        try await inWindow(always: ["nl"], pages: ["/nl": Self.dutchPage]) { controller, manager, _, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"), select: false)
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            let webView = try #require(tab.webView)
            controller.translatePage(tab: tab)
            tab.webView(webView, didCommit: nil)
            #expect(await staysUntranslated(tab))
            manager.select(tab)
            tab.reload()
            #expect(await waitFor(10) { tab.isTranslated })
        }
    }

    /// A link clicked while the page is translated, still waiting for its answer (a download's, or one you stop), leaves
    /// the page where it is: its translation goes on to the end.
    @Test func aLinkThatHasNotAnsweredDoesntEndATranslation() async throws {
        try await inWindow(offers: false, pages: ["/nl": Self.longDutchPage(480)]) { controller, manager, _, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"))
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            let webView = try #require(tab.webView)
            controller.translatePage()
            #expect(await waitFor(10) { saysTranslating(controller) })
            _ = try await webView.evaluateJavaScript("location.href = '/slow'; 0")
            #expect(await waitFor(5) { webView.isLoading && webView.url?.path == "/slow" })
            #expect(!tab.isTranslated, "translated before the link was followed")
            #expect(await waitFor(10) { tab.isTranslated })
            tab.stopLoading()
            #expect(await waitFor(5) { webView.url?.path == "/nl" })
            #expect(tab.isTranslated)
        }
    }

    /// "Translating…" is there only on its own tab. Undo stays up over it, there and on another tab, and it shows again
    /// once Undo has gone. Undo also stays as the translation is done.
    @Test func translatingLeavesAnotherToastUp() async throws {
        try await inWindow(offers: false, pages: ["/nl": Self.longDutchPage(480)]) { controller, manager, front, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"))
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            controller.translatePage()
            #expect(await waitFor(10) { saysTranslating(controller) })
            manager.select(front)
            #expect(toast(in: controller) == nil)
            manager.select(tab)
            #expect(saysTranslating(controller))
            showUndo(in: controller)
            #expect(await undoStays(in: controller))
            manager.select(front)
            #expect(showsUndo(controller))
            manager.select(tab)
            #expect(showsUndo(controller))
            #expect(!tab.isTranslated, "translated before the toast was looked at")
            Toast.hide(in: controller)
            #expect(await waitFor(10) { saysTranslating(controller) })
            showUndo(in: controller)
            #expect(await waitFor(10) { tab.isTranslated })
            #expect(showsUndo(controller))
        }
    }

    /// Text a translated page added is caught up with without a word, also when you come back to its tab.
    @Test func catchingUpSaysNothingWhenYouComeBack() async throws {
        try await inWindow(offers: false, pages: ["/nl": Self.longDutchPage(240)]) { controller, manager, front, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"))
            #expect(await waitFor(10) { tab.foreignLanguage != nil })
            let webView = try #require(tab.webView)
            controller.translatePage()
            #expect(await waitFor(10) { saysTranslating(controller) })
            _ = try await webView.evaluateJavaScript("""
                for (let i = 0; i < 300; i++) {
                  const p = document.createElement('p');
                  p.className = 'later';
                  p.textContent = `Later kwam alinea ${i} erbij, over de haven en de schepen die er aanleggen.`;
                  document.body.append(p);
                }
                0
                """)
            #expect(await waitFor(10) { tab.isTranslated })
            let caughtUp = "[...document.querySelectorAll('.later')].filter((p) => p.textContent.startsWith('[en]')).length"
            var count = 0
            for _ in 0..<250 where count == 0 {
                count = try await webView.evaluateJavaScript(caughtUp) as? Int ?? 0
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(count > 0)
            Toast.hide(in: controller)
            manager.select(front)
            manager.select(tab)
            #expect(toast(in: controller) == nil)
            count = try await webView.evaluateJavaScript(caughtUp) as? Int ?? 0
            #expect(count < 300, "caught up before the tab was left")
        }
    }

    // MARK: Reader

    private static let dutchTitle = "Een wandeling door de oude binnenstad"
    /// A story long enough to be translated in a few requests, its title with the site's name after it.
    private static let dutchStory: String = {
        let text = (0..<60).map { "<p>Dit is alinea \($0) van een lang verhaal over de oude binnenstad, haar markten, en de mensen die er wonen.</p>" }
        return "<html lang=\"nl\"><head><title>\(dutchTitle) - De Krant</title></head><body><article><h1>\(dutchTitle)</h1>\(text.joined())</article></body></html>"
    }()

    /// Whether Reader comes to show what's `wanted` of its language, title, and first and last paragraphs.
    private func readerShows(_ controller: BrowserWindowController, _ wanted: ([String]) -> Bool) async -> Bool {
        let read = "[document.documentElement.lang, ...['h1.title', 'article p', 'article p:last-of-type'].map((s) => document.querySelector(s)?.textContent ?? '')]"
        for _ in 0..<500 {
            let shown = (try? await controller.debugReaderWebView?.runOwnScript(read)) as? [String] ?? []
            if shown.count == 4, wanted(shown) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Waits for `script`, in Zigzag's own world, to answer true.
    private func becomesTrue(_ script: String, in webView: WKWebView) async -> Bool {
        for _ in 0..<500 {
            if (try? await webView.runOwnScript(script)) as? Bool == true { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Reader on a translated page has the translation, not what was read ahead as the page loaded, and follows Show
    /// Original and Translate.
    @Test func readerShowsATranslatedPageTranslated() async throws {
        try await inWindow(offers: false, pages: ["/nl": Self.dutchStory]) { controller, manager, _, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"))
            #expect(await waitFor(10) { tab.foreignLanguage != nil && tab.webView?.isLoading == false })
            let webView = try #require(tab.webView)
            Reader.prepare(webView)
            #expect(await becomesTrue("!!(window.__zigzagReader && window.__zigzagReader.cached)", in: webView))
            controller.translatePage()
            #expect(await waitFor(10) { tab.isTranslated })
            controller.toggleReader()
            #expect(await readerShows(controller) {
                $0[0].hasPrefix("en") && $0[1] == "[en] " + Self.dutchTitle && $0[2].hasPrefix("[en] Dit is alinea 0 ") && $0[3].hasPrefix("[en] Dit is alinea 59 ")
            })
            let reader = controller.debugReaderWebView
            controller.translatePage()
            #expect(await readerShows(controller) { $0[0] == "nl" && $0[1] == Self.dutchTitle && $0[2].hasPrefix("Dit is alinea 0 ") })
            controller.translatePage()
            #expect(await readerShows(controller) { $0[0].hasPrefix("en") && $0[2].hasPrefix("[en] ") })
            #expect(controller.debugReaderWebView === reader)
        }
    }

    /// Translate with Reader up: the article turns into the translation where you are in it, with what the page added
    /// while it was translated.
    @Test func theArticleInReaderIsTranslatedWithItsPage() async throws {
        try await inWindow(offers: false, pages: ["/nl": Self.dutchStory]) { controller, manager, _, address in
            let tab = manager.newTab(url: address.appendingPathComponent("nl"))
            #expect(await waitFor(10) { tab.foreignLanguage != nil && tab.webView?.isLoading == false })
            let webView = try #require(tab.webView)
            controller.toggleReader()
            #expect(await readerShows(controller) { $0[2].hasPrefix("Dit is alinea 0 ") })
            controller.window?.layoutIfNeeded()
            let reader = try #require(controller.debugReaderWebView)
            let paragraphs = "[...document.querySelectorAll('article p')]"
            #expect(await becomesTrue("innerHeight > 100 && (\(paragraphs)[30].scrollIntoView({ block: 'start', behavior: 'instant' }), scrollY > 0)", in: reader))
            controller.translatePage()
            #expect(await becomesTrue("document.documentElement.hasAttribute('data-zigzag-translated')", in: webView))
            _ = try await webView.evaluateJavaScript("""
                const p = document.createElement('p');
                p.textContent = 'Later kwam deze alinea erbij, over de haven, en de schepen die er aanleggen.';
                document.querySelector('article').append(p); 0
                """)
            #expect(await readerShows(controller) { $0[2].hasPrefix("[en] ") && $0[3].hasPrefix("[en] Later kwam ") })
            #expect(controller.debugReaderWebView === reader)
            #expect(await becomesTrue("\(paragraphs).findIndex((p) => p.getBoundingClientRect().bottom > 1) === 30", in: reader))
        }
    }

    /// Reader's title is the page's heading in translation, once, and its text is set in the language translated into.
    @Test func theTitleInReaderIsTheTranslatedHeading() async throws {
        let (webView, loading) = await page(Self.dutchStory, scripts: Reader.scripts)
        defer { _ = loading }
        let text = await PageTranslator.text(in: webView)
        var words: [Int: String] = [:]
        for (index, piece) in text.pieces.enumerated() {
            words[index] = piece == Self.dutchTitle ? "A walk through the old town" : "Paragraph \(index) of a long story about the old town, its markets, and the people who live there."
        }
        await PageTranslator.apply(words, in: webView, into: Self.english)
        let translated = try #require(await Reader.article(in: webView))
        #expect(translated.title == "A walk through the old town")
        #expect(translated.content.contains("Paragraph 1 of") && !translated.content.contains("A walk through"))
        #expect(translated.lang.hasPrefix("en"))
        PageTranslator.restore(in: webView)
        let original = try #require(await Reader.article(in: webView))
        #expect(original.title == Self.dutchTitle && original.lang == "nl")
    }
}
