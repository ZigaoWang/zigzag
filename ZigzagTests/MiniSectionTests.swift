import AppKit
import CoreGraphics
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Collects what the section picker posts from a page.
@MainActor
private final class PickerMessageRecorder: NSObject, WKScriptMessageHandler {
    var messages: [[String: Any]] = []
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { messages.append(body) }
    }
}

/// Taking part of a page into Zigzag Mini (#784): the live page is borrowed and clipped to the picked element's box,
/// scaled through `pageZoom` while its CSS layout viewport stays the same.
@MainActor
@Suite struct MiniSectionTests {
    /// The smaller direction wins, so all of the element shows and only the page around it is cut off.
    @Test func theElementFillsTheWindow() {
        let size = CGSize(width: 300, height: 200)
        #expect(MiniSection.scale(for: size, in: CGSize(width: 600, height: 400)) == 2)
        // A window of another shape leaves room rather than cropping the choice.
        #expect(MiniSection.scale(for: size, in: CGSize(width: 300, height: 600)) == 1)
        // Nothing to scale from, and nothing to scale into.
        #expect(MiniSection.scale(for: .zero, in: CGSize(width: 300, height: 300)) == 1)
        #expect(MiniSection.scale(for: size, in: .zero) == 1)
    }

    /// Beyond the range the zoom buttons step through, a section isn't scaled: a 40pt box can't make a 900pt window
    /// twenty times its size. The range is the zoom buttons' own.
    @Test func theScaleStaysWithTheZoomButtons() {
        #expect(MiniSection.scale(for: CGSize(width: 10, height: 10), in: CGSize(width: 900, height: 900))
                == MiniSection.scaleRange.upperBound)
        #expect(MiniSection.scale(for: CGSize(width: 4000, height: 4000), in: CGSize(width: 300, height: 200))
                == MiniSection.scaleRange.lowerBound)
        #expect(CGFloat(MiniSection.scaleRange.lowerBound) == ZoomLevels.steps.first)
        #expect(CGFloat(MiniSection.scaleRange.upperBound) == ZoomLevels.steps.last)
    }

    /// The strict crop's box is the element's box at its scale, centered in the card, and the page inside it is
    /// offset so the element's top left meets the box's top left.
    @Test func theElementBoxIsTheStrictCropAndThePageIsOffsetInsideIt() {
        let crop = MiniSectionCrop(element: CGRect(x: 40, y: 120, width: 300, height: 200),
                                   viewport: CGSize(width: 1000, height: 800), scale: 2)
        let content = NSRect(x: 10, y: 20, width: 800, height: 600)
        let layout = PageCardView.sectionCropLayout(crop: crop, in: content)
        #expect(layout.frame == NSRect(x: 110, y: 120, width: 600, height: 400))
        #expect(layout.holder == NSRect(x: -80, y: -960, width: 2000, height: 1600))
        // In the clipped box's coordinates the page's element fills the box from its top left.
        let elementLeft = layout.holder.minX + crop.element.minX * crop.scale
        let elementTop = layout.holder.maxY - crop.element.minY * crop.scale
        #expect(abs(elementLeft) < 0.001)
        #expect(abs(elementTop - layout.frame.height) < 0.001)
        #expect(abs(crop.element.width * crop.scale - layout.frame.width) < 0.001)
        #expect(abs(crop.element.height * crop.scale - layout.frame.height) < 0.001)
    }

    /// The window opens at the element's size, plus the strip, but not so small it's unreadable nor so large it covers
    /// the screen.
    @Test func theWindowTakesTheElementsSize() {
        let strip = Tokens.Metric.miniStripHeight
        #expect(MiniSection.windowSize(for: CGSize(width: 320, height: 240)) == CGSize(width: 360, height: 270))
        #expect(MiniSection.windowSize(for: CGSize(width: 4, height: 4)) == Tokens.Metric.miniWindowMinSize)
        #expect(MiniSection.windowSize(for: CGSize(width: 3000, height: 3000)) == CGSize(width: 900, height: 720 + strip))
        // A screen smaller than the element still gives a window that fits.
        #expect(MiniSection.windowSize(for: CGSize(width: 3000, height: 3000), on: CGSize(width: 600, height: 500))
                == CGSize(width: 600, height: 500))
    }

    /// The picker's message is read back with its size; a click on nothing is not a section.
    @Test func thePickersAnswerBecomesASection() throws {
        let picked = try #require(MiniSection.section(in: ["section": "body > aside:nth-of-type(1)", "width": 300, "height": 200]))
        #expect(picked.selector == "body > aside:nth-of-type(1)")
        #expect(picked.size == CGSize(width: 300, height: 200))
        #expect(MiniSection.section(in: [:]) == nil)
        #expect(MiniSection.section(in: ["section": "", "width": 300, "height": 200]) == nil)
        #expect(MiniSection.section(in: ["section": "#a", "width": 4, "height": 200]) == nil)
    }

    /// Where the element is in the page's viewport and the CSS layout viewport it was measured in.
    @Test func theElementIsFollowedByItsPlace() throws {
        let placement = try #require(MiniSection.place(
            #"{"left":120,"top":80,"width":300,"height":200,"viewportWidth":1000,"viewportHeight":800}"#))
        #expect(placement == MiniSectionPlacement(rect: CGRect(x: 120, y: 80, width: 300, height: 200),
                                                  viewport: CGSize(width: 1000, height: 800)))
        // Gone from the page, or a box without a viewport: nothing to follow, and the Mini keeps the whole page.
        #expect(MiniSection.place("null") == nil)
        #expect(MiniSection.place(nil) == nil)
        #expect(MiniSection.place(#"{"left":120,"top":80,"width":300,"height":200}"#) == nil)
        #expect(MiniSection.place(#"{"left":120,"top":80,"width":300,"height":200,"viewportWidth":0,"viewportHeight":800}"#) == nil)
    }

    /// An anchor on the same page keeps the section; another page doesn't.
    @Test func anAnchorKeepsTheSection() throws {
        let page = try #require(URL(string: "https://recipe.test/supper"))
        #expect(MiniWindowController.samePage(page, try #require(URL(string: "https://recipe.test/supper#ingredients"))))
        #expect(!MiniWindowController.samePage(page, try #require(URL(string: "https://recipe.test/lunch"))))
    }

    /// Open Section and Zap Element share one overlay, each with its own message and click meaning; the section picker
    /// walks an inline element out to its block.
    @Test func thePickerNamesItsHandlerAndWalksToTheBlock() {
        let section = PageBoosts.pickerSource(accent: "#000000", hint: "Pick",
                                              message: MiniSectionPicker.messageName, section: true)
        #expect(section.contains(#"messageHandlers["zigzagSection"]"#))
        #expect(section.contains("section = true"))
        #expect(section.contains("getComputedStyle(element).display === 'inline'"))
        #expect(section.contains("getBoundingClientRect"))
        let zap = PageBoosts.pickerSource(accent: "#000000", hint: "Zap")
        #expect(zap.contains(#"messageHandlers["zigzagZap"]"#))
        #expect(zap.contains("section = false"))
    }

    /// On a real two-column recipe page, the picker outlines the ingredients box, the layout script reports its
    /// viewport-relative box and CSS viewport, and scaling it through `pageZoom` with the page's frame sized for that
    /// viewport keeps both columns side by side instead of laying the page out again.
    @Test func thePickerOutlinesTheBoxAndItFollowsWithoutLayingThePageOutAgain() async throws {
        let page = try await loadedPage(Self.recipePage)
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: "Pick",
                                                                     message: MiniSectionPicker.messageName, section: true))
        defer { _ = page.evaluateJavaScript("window.__zigzagZap && window.__zigzagZap.stop()") }
        // An inline element under the pointer is outlined as its nearest block: the list item it sits in.
        let tag = try await page.evaluateJavaScript("""
        (() => {
          window.__zigzagZap.show(document.querySelector('#ingredients li span'));
          return window.__zigzagZap.target().localName;
        })()
        """) as? String
        #expect(tag == "li")
        // The box itself is outlined as the box, and that is what the click would take.
        let picked = try #require(try await pickerPick(on: page, selector: "#ingredients"))
        #expect(picked.size == CGSize(width: 300, height: 400))
        #expect(picked.selector.contains("aside") || picked.selector.contains("ingredients"))
        // The page's columns are side by side, and the picked box is where the answer says it is.
        let before = try await layout(of: page)
        let placement = try #require(MiniSection.place(try await page.evaluateJavaScript(MiniSection.layoutScript(for: picked.selector))))
        #expect(abs(placement.rect.width - 300) < 1 && abs(placement.rect.height - 400) < 1)
        #expect(abs(placement.viewport.width - 360) < 1 && abs(placement.viewport.height - 500) < 1)
        // The ingredient box sits below the fold in the page's viewport, not at the document's scrolled top left.
        #expect(placement.rect.minY >= 400)
        #expect(before.articleTop == before.asideTop)
        #expect(before.articleWidth == 600 && before.asideWidth == 300)
        #expect(page.pageZoom == 1)
        // Scaling the crop through pageZoom and sizing the page's frame for the CSS viewport keeps the layout width
        // and both columns exactly where they were.
        let scale: CGFloat = 1.5
        page.pageZoom = scale
        page.frame.size = CGSize(width: placement.viewport.width * scale, height: placement.viewport.height * scale)
        try await Task.sleep(for: .milliseconds(150))
        let after = try await layout(of: page)
        #expect(after.articleTop == before.articleTop)
        #expect(after.asideTop == before.asideTop)
        #expect(after.articleWidth == before.articleWidth)
        #expect(after.asideWidth == before.asideWidth)
        let cssWidth = try await page.evaluateJavaScript("document.documentElement.clientWidth") as? Double
        #expect(abs((cssWidth ?? 0) - placement.viewport.width) < 1)
        #expect(page.pageZoom == scale)
    }

    /// Pointing at inline text outlines the block around it with its tag and size; the page sees none of the
    /// picker's clicks, a confirmed block goes to Zigzag Mini, and the page's own synthetic click or Esc drives nothing.
    @Test func thePickerOutlinesConfirmsAndCancelsOnThePage() async throws {
        let recorder = PickerMessageRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: MiniSectionPicker.messageName)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: MiniSectionPicker.messageName) }
        let page = try await loadedPage(Self.pickerPage, configuration: configuration)
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: MiniSectionPicker.hint,
                                                                     message: MiniSectionPicker.messageName, section: true))
        defer { _ = page.evaluateJavaScript("window.__zigzagZap && window.__zigzagZap.stop()") }
        let outlined = try await page.evaluateJavaScript("""
        (() => {
          window.__pageClicks = 0;
          document.getElementById('picker-box').addEventListener('click', () => { window.__pageClicks += 1; });
          const r = document.getElementById('picker-word').getBoundingClientRect();
          window.dispatchEvent(new MouseEvent('mousemove', { clientX: r.left + 2, clientY: r.top + 2, bubbles: true }));
          return window.__zigzagZap.target() && window.__zigzagZap.target().localName;
        })()
        """) as? String
        #expect(outlined == "p")
        let blocked = try await page.evaluateJavaScript("""
        (() => {
          const r = document.getElementById('picker-word').getBoundingClientRect();
          const down = new MouseEvent('mousedown', { clientX: r.left + 2, clientY: r.top + 2, bubbles: true, cancelable: true });
          const allowed = window.dispatchEvent(down);
          return [allowed, down.defaultPrevented];
        })()
        """) as? [Bool] ?? []
        #expect(blocked == [false, true])
        // A click the page makes up is held from the page and picks nothing.
        let clicked = try await page.evaluateJavaScript("""
        (() => {
          const r = document.getElementById('picker-word').getBoundingClientRect();
          const element = document.elementFromPoint(r.left + 2, r.top + 2);
          const click = new MouseEvent('click', { clientX: r.left + 2, clientY: r.top + 2, button: 0, bubbles: true, cancelable: true });
          const allowed = element.dispatchEvent(click);
          return [element.id, allowed, click.defaultPrevented, window.__pageClicks];
        })()
        """) as? [Any] ?? []
        #expect(clicked.count == 4)
        #expect(clicked.first as? String == "picker-word")
        #expect(clicked[1] as? Bool == false && clicked[2] as? Bool == true)
        #expect((clicked[3] as? NSNumber)?.intValue == 0)
        // A made-up Esc doesn't end it either.
        let escaped = try await page.evaluateJavaScript("""
        (() => {
          const escape = new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true });
          return window.dispatchEvent(escape);
        })()
        """) as? Bool
        #expect(escaped == true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(recorder.messages.isEmpty)
        // The user's click, as the picker takes it: the block around the word, for Zigzag Mini.
        _ = try await page.evaluateJavaScript("window.__zigzagZap.pick(document.getElementById('picker-word'))")
        for _ in 0..<100 where recorder.messages.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let picked = try #require(recorder.messages.compactMap(MiniSection.section(in:)).first)
        #expect(picked.size.width > 100 && picked.size.height >= 8)
        #expect(picked.selector.contains("p"))
        #expect(!MiniSectionPicker.hint.isEmpty)
    }

    /// Started from the right-click menu, the picker outlines the block under the right-clicked point before the
    /// pointer moves, and a made-up Return doesn't take it.
    @Test func thePickerStartsOnTheRightClickedBlock() async throws {
        let recorder = PickerMessageRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: MiniSectionPicker.messageName)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: MiniSectionPicker.messageName) }
        let page = try await loadedPage(Self.pickerPage, configuration: configuration)
        let word = try await page.evaluateJavaScript("""
        (() => { const r = document.getElementById('picker-word').getBoundingClientRect(); return [r.left + 2, r.top + 2]; })()
        """) as? [Double] ?? []
        #expect(word.count == 2)
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: "Pick", message: MiniSectionPicker.messageName,
                                                                     section: true, start: CGPoint(x: word[0], y: word[1])))
        defer { _ = page.evaluateJavaScript("window.__zigzagZap && window.__zigzagZap.stop()") }
        let outlined = try await page.evaluateJavaScript("window.__zigzagZap.target() && window.__zigzagZap.target().id") as? String
        #expect(outlined == "picker-line")
        let allowed = try await page.evaluateJavaScript("""
        window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }))
        """) as? Bool
        #expect(allowed == true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(recorder.messages.isEmpty)
        // Without a point, nothing is outlined until the pointer moves.
        _ = try await page.evaluateJavaScript("window.__zigzagZap.stop()")
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: "Pick", message: MiniSectionPicker.messageName,
                                                                     section: true))
        let none = try await page.evaluateJavaScript("window.__zigzagZap.target() === null") as? Bool
        #expect(none == true)
    }

    // MARK: - A page to pick from

    /// A small page for the picker's own messages: inline text inside a block.
    static let pickerPage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    body { margin: 0; font: 16px sans-serif; }
    #picker-box { width: 300px; height: 200px; padding: 10px; background: #eee; }
    </style></head><body><div id="picker-box"><p id="picker-line"><span id="picker-word">Words</span></p></div></body></html>
    """

    /// A two-column recipe: a long story left and the ingredients box right, below the fold until it is picked.
    static let recipePage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    body { margin: 0; font: 16px sans-serif; }
    main { display: flex; align-items: flex-start; gap: 20px; width: 1400px; margin-top: 500px; }
    article { width: 600px; height: 1600px; background: #fafafa; }
    #ingredients { width: 300px; height: 400px; padding: 20px; box-sizing: border-box; background: #eee; }
    article p { width: 500px; }
    </style></head><body><main><article><h1>Supper</h1><p>Story text.</p></article>\
    <aside id="ingredients"><h2>Ingredients</h2><ul><li><span>Flour</span></li><li>Butter</li><li>Sugar</li></ul></aside>\
    </main></body></html>
    """

    private struct Layout {
        let articleTop: Double, asideTop: Double, articleWidth: Double, asideWidth: Double
    }

    private func layout(of page: WKWebView) async throws -> Layout {
        let answer = try await page.evaluateJavaScript("""
        (() => {
          const a = document.querySelector('article');
          const i = document.getElementById('ingredients');
          return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
        })()
        """) as? [Double] ?? []
        let values = answer
        #expect(values.count == 4)
        return Layout(articleTop: values[0], asideTop: values[1], articleWidth: values[2], asideWidth: values[3])
    }

    private func viewportRect(of page: WKWebView, selector: String) async throws -> CGRect {
        let answer = try await page.evaluateJavaScript("""
        (() => {
          const r = document.querySelector('\(selector)').getBoundingClientRect();
          return [r.left, r.top, r.width, r.height];
        })()
        """) as? [Double] ?? []
        let values = answer
        #expect(values.count == 4)
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }

    /// What the active section picker would take for `selector`: the block it outlines, its size and a selector.
    private func pickerPick(on page: WKWebView, selector: String) async throws -> MiniSection? {
        let answer = try await page.evaluateJavaScript("""
        (() => {
          const element = document.querySelector('\(selector)');
          if (!element) return null;
          window.__zigzagZap.show(element);
          const target = window.__zigzagZap.target();
          if (!target) return null;
          const r = target.getBoundingClientRect();
          const found = window.ZigzagBoostSelector(target);
          return found ? JSON.stringify({ section: found, width: Math.round(r.width), height: Math.round(r.height) }) : null;
        })()
        """) as? String
        guard let answer, let data = answer.data(using: .utf8),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return MiniSection.section(in: body)
    }

    private func loadedPage(_ html: String, size: CGSize = CGSize(width: 360, height: 500),
                            configuration: WKWebViewConfiguration = WKWebViewConfiguration()) async throws -> WKWebView {
        let page = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        page.loadHTMLString(html, baseURL: URL(string: "https://recipe.test/"))
        for _ in 0..<200 where page.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        for _ in 0..<100 {
            if try await page.evaluateJavaScript("document.readyState") as? String == "complete" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        return page
    }
}
