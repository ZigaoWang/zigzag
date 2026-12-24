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

/// Taking part of a page into Zigzag Mini (#784): the element is followed by a selector in a fixed CSS layout box,
/// and the window stays locked to the element's aspect ratio with resizing as a linear zoom, drawn at a capped render
/// scale with magnification compensating.
@MainActor
@Suite struct MiniSectionTests {
    /// The smaller direction wins, so all of the element shows and only the page around it is cut off.
    @Test func theElementFillsTheWindow() {
        let size = CGSize(width: 300, height: 200)
        #expect(MiniSection.magnification(for: size, in: CGSize(width: 600, height: 400)) == 2)
        // A window of another shape leaves room rather than cropping the choice.
        #expect(MiniSection.magnification(for: size, in: CGSize(width: 300, height: 600)) == 1)
        // Nothing to scale from, and nothing to scale into.
        #expect(MiniSection.magnification(for: .zero, in: CGSize(width: 300, height: 300)) == 1)
        #expect(MiniSection.magnification(for: size, in: .zero) == 1)
    }

    /// Beyond the range the zoom buttons step through, a section still fits: WebKit itself has no such limit, and a
    /// fixed box must never be cropped or letterboxed because the fit fell outside the button steps.
    @Test func theFitIsNotClampedToTheZoomButtons() {
        #expect(MiniSection.magnification(for: CGSize(width: 10, height: 10), in: CGSize(width: 900, height: 900)) == 90)
        #expect(MiniSection.magnification(for: CGSize(width: 4000, height: 4000), in: CGSize(width: 300, height: 200)) == 0.05)
        #expect(MiniSection.magnification(for: .zero, in: CGSize(width: 900, height: 900)) == 1)
        #expect(CGFloat(MiniSection.magnificationRange.lowerBound) == ZoomLevels.steps.first)
        #expect(CGFloat(MiniSection.magnificationRange.upperBound) == ZoomLevels.steps.last)
    }

    /// The window opens at the element's aspect ratio: small elements at natural size (grown only to the minimum
    /// readable width when that still fits), and elements larger than the room scale down uniformly to fit it, even
    /// when that fit is below 0.5. Nothing is fitted by cropping or by distorting the aspect ratio.
    @Test func theWindowOpensAtNaturalSizeAndCapsToTheRoom() {
        let strip = Tokens.Metric.miniStripHeight
        let small = MiniSection.windowSize(for: CGSize(width: 320, height: 240))
        #expect(abs(small.width - 360) < 0.01)
        #expect(abs(small.height - (270 + strip)) < 0.01)
        #expect(abs((small.height - strip) / small.width - 0.75) < 0.001)
        let tiny = MiniSection.windowSize(for: CGSize(width: 4, height: 4))
        #expect(abs(tiny.width - 360) < 0.01)
        #expect(abs(tiny.height - (360 + strip)) < 0.01)
        #expect(abs((tiny.height - strip) / tiny.width - 1) < 0.01)
        // A big element scales down to fill the room while keeping its shape.
        let huge = MiniSection.windowSize(for: CGSize(width: 3000, height: 3000))
        #expect(abs(huge.width - 720) < 0.5)
        #expect(abs(huge.height - (720 + strip)) < 0.5)
        #expect(abs((huge.height - strip) / huge.width - 1) < 0.01)
        // A 16:9 element fits the 900x720 room by width, at a scale below 0.5.
        let hd = MiniSection.opening(for: CGSize(width: 1920, height: 1080))
        #expect(hd.scale < 0.5)
        #expect(abs(hd.scale - 900.0 / 1920.0) < 0.0001)
        #expect(abs(hd.size.width - 900) < 0.5)
        #expect(abs(hd.size.height - (1080 * hd.scale + strip)) < 0.5)
        // A huge tall element scales down to fit by height and is still aspect-locked, never a scroller shape.
        let tall = MiniSection.opening(for: CGSize(width: 1800, height: 10555))
        #expect(tall.scale < 0.1)
        #expect(abs(tall.size.height - (720 + strip)) < 0.5)
        #expect(abs(tall.size.width - (1800 * tall.scale).rounded()) < 0.5)
        #expect(abs((tall.size.width) / (tall.size.height - strip) - 1800.0 / 10555.0) < 0.01)
        // A screen smaller than the element still gives an aspect-locked window that fits it.
        let screen = CGSize(width: 600, height: 500)
        let onScreen = MiniSection.windowSize(for: CGSize(width: 3000, height: 3000), on: screen)
        #expect(onScreen.height <= 500 + 0.5)
        #expect(onScreen.width <= 600 + 0.5)
        #expect(abs(onScreen.width - onScreen.height + strip) < 1.5)
        // Zero is unusable: fall back to the ordinary smallest Mini rather than a zero-sized window.
        #expect(MiniSection.windowSize(for: .zero) == Tokens.Metric.miniWindowMinSize)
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

    /// Where the element is now is what the Mini scrolls to, in CSS pixels from the page's top left.
    @Test func theElementIsFollowedByItsPlace() throws {
        let place = try #require(MiniSection.place(#"{"x":120,"y":80,"width":300,"height":200}"#))
        #expect(place == CGRect(x: 120, y: 80, width: 300, height: 200))
        // Gone from the page: nothing to follow, and the Mini keeps the whole page.
        #expect(MiniSection.place("null") == nil)
        #expect(MiniSection.place(nil) == nil)
    }

    /// After scrolling, the element's actual box in the viewport is what the page holder is offset by. This catches
    /// scroll clamping at the page edges and keeps the clip exact.
    @Test func theMeasuredViewportBoxIsReadBack() throws {
        let box = try #require(MiniSection.viewportPlace(#"{"left":0,"top":50,"width":300,"height":200}"#))
        #expect(box == CGRect(x: 0, y: 50, width: 300, height: 200))
        #expect(MiniSection.viewportPlace("null") == nil)
        #expect(MiniSection.viewportPlace(nil) == nil)
        #expect(MiniSection.viewportPlace(#"{"left":0,"width":300,"height":200}"#) == nil)
        #expect(MiniSection.viewportPlace(#"{"left":0,"top":0,"width":0,"height":200}"#) == nil)
    }

    /// The fixed crop fills the room exactly: the clip is the whole room, and the holder is the capped render frame,
    /// offset so the element's box meets the clip's top-left. The render scale keeps the holder near the picked box
    /// rather than the whole layout at the presentation scale. No bars and no scroll offsets are involved. Y is
    /// measured from the bottom in the holder's unflipped AppKit coordinates.
    @Test func theElementBoxFillsTheClipAndTheHolderKeepsTheSourceLayout() {
        let layoutSize = CGSize(width: 1000, height: 800)
        let element = CGRect(x: 0, y: 40, width: 300, height: 200)
        let scale: CGFloat = 2
        let render = MiniSection.renderScale(for: element.size, layout: layoutSize, presentationScale: scale)
        #expect(abs(render - 0.6) < 0.0001)
        let frame = MiniSection.renderedFrameSize(layout: layoutSize, renderScale: render)
        #expect(frame.width < layoutSize.width * scale && frame.height < layoutSize.height * scale)
        let crop = MiniSectionCrop(element: element, scale: scale, renderScale: render)
        let content = NSRect(x: 10, y: 20, width: 600, height: 400)
        let layout = PageCardView.sectionCropLayout(crop: crop, layoutSize: layoutSize, in: content)
        // The clip is the whole room, never centered or capped around the element.
        #expect(layout.frame == content)
        #expect(abs(layout.holder.width - frame.width) < 0.001)
        #expect(abs(layout.holder.height - frame.height) < 0.001)
        // The holder is offset in the clip's local coordinates so the element's top-left is at the clip's top-left.
        #expect(abs(layout.holder.minX) < 0.001)
        #expect(abs(layout.holder.minY - (content.height - frame.height + element.minY * scale)) < 0.001)
        #expect(layout.holder.minX <= 0.001 && layout.holder.maxX >= content.width - 0.001)
        #expect(layout.holder.minY <= 0.001 && layout.holder.maxY >= content.height - 0.001)
        let elementLeft = layout.holder.minX + crop.element.minX * crop.scale
        let elementTop = layout.holder.minY + layout.holder.height - crop.element.minY * crop.scale
        let elementBottom = elementTop - crop.element.height * crop.scale
        #expect(abs(elementLeft) < 0.001)
        #expect(abs(elementTop - layout.frame.height) < 0.001)
        #expect(abs(elementBottom) < 0.001)
        #expect(abs(crop.element.width * crop.scale - layout.frame.width) < 0.001)
        #expect(abs(crop.element.height * crop.scale - layout.frame.height) < 0.001)
    }

    /// Opening a big element shrinks it uniformly to fit the room, keeping its aspect ratio and its layout at the
    /// captured viewport (expanded only in width when the element is wider). The frame is the render frame needed to
    /// cover the element at the captured layout height, still bounded by the room rather than the element's layout
    /// times a huge `pageZoom`.
    @Test func theOpeningIsNotLimitedToTheCapturedLayoutViewport() {
        let strip = Tokens.Metric.miniStripHeight
        let layout = CGSize(width: 800, height: 600)
        let tall = MiniSection.opening(for: CGSize(width: 300, height: 3000))
        #expect(abs(tall.scale - 0.24) < 0.001)
        #expect(abs(tall.size.width - 72) < 0.5)
        #expect(abs(tall.size.height - (720 + strip)) < 0.5)
        let wide = MiniSection.opening(for: CGSize(width: 3000, height: 300))
        #expect(abs(wide.scale - 0.3) < 0.001)
        #expect(abs(wide.size.width - 900) < 0.5)
        #expect(abs(wide.size.height - (90 + strip)) < 0.5)
        let square = MiniSection.opening(for: CGSize(width: 3000, height: 3000))
        #expect(abs(square.scale - 0.24) < 0.001)
        #expect(abs(square.size.width - 720) < 0.5)
        #expect(abs(square.size.height - (720 + strip)) < 0.5)
        // The same for a captured source viewport: a huge element doesn't open as a scroller or lose its shape.
        let huge = CGSize(width: 1800, height: 10555)
        let imported = CGSize(width: 1920, height: 1080)
        let viewport = MiniSection.layoutViewport(for: huge, viewport: imported)
        #expect(viewport == imported)
        let opening = MiniSection.opening(for: huge)
        let render = MiniSection.renderScale(for: huge, layout: viewport, presentationScale: opening.scale)
        let rawRender = opening.scale * (huge.height / viewport.height)
        #expect(render >= rawRender - 0.0001 && render - rawRender < 1 / viewport.width + 0.0001)
        let frame = MiniSection.renderedFrameSize(layout: viewport, renderScale: render)
        #expect(abs(frame.height - 720) < 1)
        #expect(abs(frame.width - frame.height * viewport.width / viewport.height) < 1)
        #expect(frame.width <= 1281, "frame \(frame) should stay bounded by the captured aspect and room height")
        #expect(abs(opening.size.width - (huge.width * opening.scale).rounded()) < 0.5)
        // The captured layout width stays intact; the height stays at the source viewport too.
        let another = MiniSection(selector: "#a", size: huge, viewport: imported)
        #expect(another.layoutViewport == imported)
    }

    /// A wide, short element's minimum window never exceeds its opening frame, and every minimum keeps the element's
    /// aspect ratio.
    @Test func theMinimumWindowNeverExceedsTheOpening() {
        let strip = Tokens.Metric.miniStripHeight
        let screen = CGSize(width: 1440, height: 900)
        for size in [CGSize(width: 1200, height: 50), CGSize(width: 100, height: 3000), CGSize(width: 320, height: 240),
                     CGSize(width: 1920, height: 1080), CGSize(width: 3000, height: 3000)] {
            let opening = MiniSection.opening(for: size, on: screen)
            let minimum = MiniSection.minimumWindowSize(for: size, on: screen)
            #expect(minimum.width <= opening.size.width + 0.5, "\(size): min \(minimum) > opening \(opening.size)")
            #expect(minimum.height <= opening.size.height + 0.5, "\(size): min \(minimum) > opening \(opening.size)")
            let minRoom = CGSize(width: minimum.width, height: max(1, minimum.height - strip))
            #expect(abs(minRoom.width / max(1, minRoom.height) - size.width / size.height) < 0.02,
                    "\(size): minimum \(minimum) is not aspect-locked")
        }
    }

    /// Zoom and resize bounds are coherent with the opening fit: big elements can zoom in up to the screen fit,
    /// small ones down to the minimum readable width, and a tall element already below that width cannot zoom below
    /// its opening fit.
    @Test func theAspectLockedScaleBoundsAreCoherent() {
        let screen = CGSize(width: 1440, height: 900)
        let strip = Tokens.Metric.miniStripHeight
        let regular = CGSize(width: 600, height: 400)
        #expect(abs(MiniSection.opening(for: regular, on: screen).scale - 1) < 0.001)
        #expect(abs(MiniSection.minimumScale(for: regular, on: screen) - 0.6) < 0.001)
        let regularMax = MiniSection.maximumScale(for: regular, on: screen)
        #expect(abs(regularMax - min(1440.0 / 600.0, (900 - strip) / 400.0)) < 0.001)
        let hd = CGSize(width: 1920, height: 1080)
        #expect(abs(MiniSection.openingScale(for: hd, on: screen) - 900.0 / 1920.0) < 0.0001)
        #expect(abs(MiniSection.minimumScale(for: hd, on: screen) - 360.0 / 1920.0) < 0.0001)
        let hdMax = MiniSection.maximumScale(for: hd, on: screen)
        #expect(abs(hdMax - min(1440.0 / 1920.0, (900 - strip) / 1080.0)) < 0.0001)
        #expect(hdMax > MiniSection.openingScale(for: hd, on: screen))
        let tall = CGSize(width: 300, height: 3000)
        #expect(abs(MiniSection.minimumScale(for: tall, on: screen) - MiniSection.openingScale(for: tall, on: screen)) < 0.0001)
        let tallMax = MiniSection.maximumScale(for: tall, on: screen)
        #expect(tallMax >= MiniSection.minimumScale(for: tall, on: screen))
    }

    /// The zoom buttons step outward from a fit beyond the buttons' own range instead of jumping inward to its nearest
    /// end.
    @Test func theZoomButtonsStepOutwardFromAFitOutsideTheirRange() {
        let below = MiniSection.zoomStep(from: 0.24, by: 1)
        #expect(below > 0.24)
        let belowOut = MiniSection.zoomStep(from: 0.24, by: -1)
        #expect(belowOut < 0.24)
        let above = MiniSection.zoomStep(from: 72, by: 1)
        #expect(above > 72)
        let aboveOut = MiniSection.zoomStep(from: 72, by: -1)
        #expect(aboveOut < 72)
        #expect(MiniSection.zoomStep(from: 1, by: 1) == ZoomLevels.step(1, by: 1))
        #expect(MiniSection.zoomStep(from: 1, by: -1) == ZoomLevels.step(1, by: -1))
    }

    /// A tall element is scaled down uniformly to fit the window's aspect-locked room; the fixed layout viewport keeps
    /// the captured height, and the holder is the render frame needed to cover the element at that height within the
    /// layout's aspect ratio, bounded by the room rather than the layout times the fit scale.
    @Test func aTallElementScalesDownWithACappedHolder() {
        let element = CGSize(width: 1800, height: 10555)
        let viewport = CGSize(width: 1920, height: 1080)
        let layoutSize = MiniSection.layoutViewport(for: element, viewport: viewport)
        #expect(layoutSize == viewport)
        let scale = MiniSection.openingScale(for: element)
        #expect(scale < 0.1)
        let render = MiniSection.renderScale(for: element, layout: layoutSize, presentationScale: scale)
        let rawRender = scale * (element.height / layoutSize.height)
        #expect(render >= rawRender - 0.0001 && render - rawRender < 1 / layoutSize.width + 0.0001)
        let frame = MiniSection.renderedFrameSize(layout: layoutSize, renderScale: render)
        #expect(abs(frame.height - 720) < 0.5)
        #expect(abs(frame.width - frame.height * layoutSize.width / layoutSize.height) < 1)
        #expect(frame.width <= 1281)
        let content = NSRect(x: 0, y: 0, width: element.width * scale, height: element.height * scale)
        let crop = MiniSectionCrop(element: CGRect(origin: .zero, size: element), scale: scale, renderScale: render)
        let layout = PageCardView.sectionCropLayout(crop: crop, layoutSize: layoutSize, in: content)
        #expect(layout.frame == content)
        #expect(abs(layout.holder.width - frame.width) < 0.001)
        #expect(abs(layout.holder.height - frame.height) < 0.001)
        // The element fills the room exactly at its top-left, with no bars or cut-offs.
        let elementLeft = layout.holder.minX
        let elementTop = layout.holder.minY + layout.holder.height
        let elementBottom = elementTop - element.height * scale
        #expect(abs(elementLeft) < 0.001)
        #expect(abs(elementTop - content.height) < 0.001)
        #expect(abs(elementBottom) < 0.001)
        #expect(abs(element.width * scale - content.width) < 0.001)
        #expect(abs(element.height * scale - content.height) < 0.001)
    }

    /// An element near the page's bottom or side, still offset in the fixed viewport after clamped placement, fills
    /// the clip from its own top-left while the capped render holder covers the whole clip.
    @Test func anElementNearThePageEdgeFillsTheClipFromItsMeasuredBox() {
        let layoutSize = CGSize(width: 800, height: 600)
        let original = CGRect(x: 500, y: 500, width: 300, height: 100)
        let scale: CGFloat = 1.2
        let render = MiniSection.renderScale(for: original.size, layout: layoutSize, presentationScale: scale)
        #expect(abs(render - 0.45) < 0.0001)
        let frame = MiniSection.renderedFrameSize(layout: layoutSize, renderScale: render)
        let visible = CGSize(width: frame.width / scale, height: frame.height / scale)
        let scroll = CGPoint(x: min(original.minX, max(0, layoutSize.width - visible.width)),
                             y: min(original.minY, max(0, layoutSize.height - visible.height)))
        let element = CGRect(x: original.minX - scroll.x, y: original.minY - scroll.y,
                             width: original.width, height: original.height)
        let content = NSRect(x: 0, y: 0, width: element.width * scale, height: element.height * scale)
        let crop = MiniSectionCrop(element: element, scale: scale, renderScale: render)
        let layout = PageCardView.sectionCropLayout(crop: crop, layoutSize: layoutSize, in: content)
        #expect(layout.frame == content)
        #expect(abs(layout.holder.width - frame.width) < 0.001)
        #expect(abs(layout.holder.height - frame.height) < 0.001)
        let elementLeft = layout.holder.minX + element.minX * scale
        let elementTop = layout.holder.minY + layout.holder.height - element.minY * scale
        let elementBottom = elementTop - element.height * scale
        #expect(abs(elementLeft) < 0.001)
        #expect(abs(elementTop - content.height) < 0.001)
        #expect(abs(elementBottom) < 0.001)
        // The capped holder still covers the whole clip, so the visible part of the element is always painted.
        #expect(layout.holder.minX <= 0.001 && layout.holder.maxX >= content.width - 0.001)
        #expect(layout.holder.minY <= 0.001 && layout.holder.maxY >= content.height - 0.001)
    }

    /// Before the first crop is measured, the section card holds the fixed layout at the opening render scale, so the
    /// holder already has its final capped frame size instead of jumping from scale 1 when the crop arrives.
    @Test func theHolderUsesTheCappedRenderScaleBeforeTheFirstCrop() async throws {
        let content = NSRect(x: 0, y: 0, width: 72, height: 720)
        let layoutSize = CGSize(width: 800, height: 600)
        let element = CGSize(width: 300, height: 3000)
        let render = MiniSection.renderScale(for: element, layout: layoutSize, presentationScale: 0.24)
        let layout = PageCardView.sectionCropLayout(crop: nil, layoutSize: layoutSize,
                                                    renderScale: render, in: content)
        #expect(layout.frame == content)
        let frame = MiniSection.renderedFrameSize(layout: layoutSize, renderScale: render)
        #expect(abs(layout.holder.width - frame.width) < 0.001)
        #expect(abs(layout.holder.height - frame.height) < 0.001)
        #expect(abs(layout.holder.minX) < 0.001)
        #expect(abs(layout.holder.minY - (content.height - frame.height)) < 0.001)
        let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 72, height: 720))
        card.setSectionLayout(layoutSize, renderScale: render)
        #expect(card.sectionLayoutSize == layoutSize)
        #expect(abs(card.sectionLayoutScale - render) < 0.001)
        card.setSectionLayout(nil)
        #expect(card.sectionLayoutSize == nil)
        #expect(card.sectionLayoutScale == 1)
    }

    /// Showing the page in a section card keeps its holder in the section clip immediately, not briefly re-parented
    /// into the whole-page clip before layout moves it back.
    @Test func showingASectionCardKeepsTheHolderInTheSectionClip() async throws {
        let tab = Tab(url: try #require(URL(string: "https://example.test/section")), spaceID: UUID())
        let webView = tab.ensureWebView(initialSize: CGSize(width: 800, height: 600))
        let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        card.setSectionLayout(CGSize(width: 800, height: 600))
        card.show(webView)
        #expect(card.sectionLayoutSize == CGSize(width: 800, height: 600))
        #expect(card.debugSectionHolderInClip)
        #expect(!card.debugSectionClipHidden)
    }

    /// At every render scale the web view frame is whole points wide and `pageZoom` is frame ÷ layout width, so
    /// WebKit lays the page out at exactly the captured width instead of flooring a fractional frame.
    @Test func everyRenderScaleKeepsTheExactLayoutWidth() async throws {
        let layout = CGSize(width: 1263, height: 711)
        let element = CGSize(width: 600, height: 400)
        let page = try await loadedPage("<!doctype html><html><body style=\"margin:0\"><div id=\"picked\" style=\"width:600px;height:400px\"></div></body></html>",
                                        size: layout)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 900), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView?.addSubview(page)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#picked", gutters: nil))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        var misses: [String] = []
        for step in 0...26 {
            let scale = 0.2 + CGFloat(step) * 0.05
            let render = MiniSection.renderScale(for: element, layout: layout, presentationScale: scale)
            let frame = MiniSection.renderedFrameSize(layout: layout, renderScale: render)
            #expect(frame.width == frame.width.rounded() && frame.height == frame.height.rounded())
            #expect(abs(frame.width / render - layout.width) < 0.001)
            page.frame = NSRect(origin: .zero, size: frame)
            page.pageZoom = render
            page.magnification = scale / render
            var width: Double?
            for _ in 0..<50 {
                width = try await page.evaluateJavaScript("document.documentElement.clientWidth") as? Double
                if width == Double(layout.width) { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            if width != Double(layout.width) {
                misses.append("scale \(scale): clientWidth \(String(describing: width)), frame \(frame), pageZoom \(render)")
            }
        }
        #expect(misses.isEmpty, "\(misses)")
    }

    /// Without a captured source viewport, a section lays its page out at a fixed desktop box, expanding only its
    /// width for a wider element and never stretching height to the element or the Mini window's changing size.
    @Test func aSectionWithoutACapturedViewportHasAFixedLayoutBox() {
        let small = MiniSection(selector: "#a", size: CGSize(width: 300, height: 200))
        #expect(small.layoutViewport == CGSize(width: 1024, height: 768))
        let tall = MiniSection(selector: "#a", size: CGSize(width: 300, height: 3000))
        #expect(tall.layoutViewport == CGSize(width: 1024, height: 768))
        let captured = MiniSection(selector: "#a", size: CGSize(width: 300, height: 200), viewport: CGSize(width: 700, height: 500))
        #expect(captured.layoutViewport == CGSize(width: 700, height: 500))
        // The fixed layout viewport expands in width for an element wider than the captured one, never in height.
        let larger = MiniSection(selector: "#a", size: CGSize(width: 600, height: 400), viewport: CGSize(width: 400, height: 300))
        #expect(larger.layoutViewport == CGSize(width: 600, height: 300))
        let picked = try? #require(MiniSection.section(in: ["section": "#a", "width": 300, "height": 200,
                                                            "viewportWidth": 700, "viewportHeight": 500,
                                                            "scrollbarWidth": 17, "scrollbarHeight": 0]))
        #expect(picked?.viewport == CGSize(width: 700, height: 500))
        #expect(picked?.gutters == CGSize(width: 17, height: 0))
    }

    /// In-place isolation keeps the source page's width when the picker captured always-visible scrollbars: it
    /// reserves the captured gutter instead of giving the layout extra width and reflowing it.
    @Test func theIsolationKeepsThePageWidthWithAlwaysVisibleScrollbars() async throws {
        let page = try await loadedPage(Self.isolationPage)
        // Simulate a legacy 17px scrollbar in both JS worlds: the assertions below read `clientWidth` in the page
        // world, and the source gutter is captured explicitly in layout CSS pixels.
        _ = try await page.evaluateJavaScript("""
        (() => {
          Object.defineProperty(document.documentElement, 'clientWidth', { configurable: true, get() { return 343; } });
        })()
        """)
        _ = try await page.runOwnScript("""
        Object.defineProperty(document.documentElement, 'clientWidth', { configurable: true, get() { return 343; } }); 0
        """)
        let before = try await page.evaluateJavaScript("""
        (() => {
          const r = document.querySelector('#picked').getBoundingClientRect();
          const b = document.body.getBoundingClientRect();
          return [innerWidth, document.documentElement.clientWidth, b.width, r.width, r.height];
        })()
        """) as? [Double] ?? []
        #expect(before.count == 5)
        #expect(before[0] == 360 && before[1] == 343, "always-visible scrollbar did not take room: \(before)")
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#picked", gutters: CGSize(width: 17, height: 0)))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        let after = try await page.evaluateJavaScript("""
        (() => {
          const r = document.querySelector('#picked').getBoundingClientRect();
          const b = document.body.getBoundingClientRect();
          const root = getComputedStyle(document.documentElement);
          const bar = getComputedStyle(document.documentElement, '::-webkit-scrollbar');
          return [innerWidth, document.documentElement.clientWidth, b.width, r.width, r.height,
                  root.overflowY, bar.width, bar.backgroundImage, root.getPropertyValue('background-color')];
        })()
        """) as? [Any] ?? []
        #expect(after.count == 9)
        #expect((after[0] as? NSNumber)?.doubleValue == before[0])
        #expect((after[1] as? NSNumber)?.doubleValue == before[1])
        #expect(abs(((after[2] as? NSNumber)?.doubleValue ?? 0) - before[2]) < 0.5)
        #expect(abs(((after[3] as? NSNumber)?.doubleValue ?? 0) - before[3]) < 0.5)
        #expect(abs(((after[4] as? NSNumber)?.doubleValue ?? 0) - before[4]) < 0.5)
        // The captured gutter is reserved as a 17px transparent scrollbar so the layout stays 343px wide.
        #expect(after[5] as? String == "scroll")
        #expect(after[6] as? String == "17px")
        // Captured gutters are already in source layout CSS pixels, so magnifying the page keeps them at 17px
        // instead of re-measuring them after `pageZoom` is applied.
        _ = try await page.runOwnScript(MiniSection.stopGuardScript)
        page.pageZoom = 0.25
        page.magnification = 4.8
        try await Task.sleep(for: .milliseconds(50))
        _ = try await page.evaluateJavaScript("""
        (() => {
          Object.defineProperty(document.documentElement, 'clientWidth', { configurable: true, get() { return 1423; } });
          Object.defineProperty(document.documentElement, 'clientHeight', { configurable: true, get() { return 1983; } });
        })()
        """)
        _ = try await page.runOwnScript("""
        Object.defineProperty(document.documentElement, 'clientWidth', { configurable: true, get() { return 1423; } });
        Object.defineProperty(document.documentElement, 'clientHeight', { configurable: true, get() { return 1983; } });
        0
        """)
        let magnifiedBefore = try await page.evaluateJavaScript("""
        (() => {
          const probe = document.createElement('div');
          probe.style.cssText = 'position:fixed;left:0;top:0;width:100vw;height:100vh;visibility:hidden';
          document.documentElement.appendChild(probe);
          const box = probe.getBoundingClientRect();
          probe.remove();
          return [innerWidth, box.width, document.documentElement.clientWidth];
        })()
        """) as? [Double] ?? []
        #expect(magnifiedBefore.count == 3)
        #expect(magnifiedBefore[0] < magnifiedBefore[1] - 10,
                "innerWidth should be the visual viewport under magnification: \(magnifiedBefore)")
        #expect(abs(magnifiedBefore[1] - 1440) < 1 && magnifiedBefore[2] == 1423)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#picked", gutters: CGSize(width: 17, height: 17)))
        let magnifiedAfter = try await page.evaluateJavaScript("""
        (() => {
          const root = getComputedStyle(document.documentElement);
          const bar = getComputedStyle(document.documentElement, '::-webkit-scrollbar');
          return [root.overflowY, bar.width, bar.height];
        })()
        """) as? [Any] ?? []
        #expect(magnifiedAfter.count == 3)
        #expect(magnifiedAfter[0] as? String == "scroll")
        #expect(magnifiedAfter[1] as? String == "17px")
        #expect(magnifiedAfter[2] as? String == "17px")
    }

    /// In-place isolation hides everything except the picked element and its descendants while preserving layout,
    /// scroll positions and scripts; cleanup restores the page.
    @Test func thePickedElementIsIsolatedInPlaceAndRestored() async throws {
        let page = try await loadedPage(Self.isolationPage)
        let targetBefore = try await page.evaluateJavaScript("""
        (() => { const r = document.querySelector('#picked').getBoundingClientRect();
                 return [r.left, r.top, r.width, r.height, document.documentElement.clientWidth,
                         document.documentElement.clientHeight, innerWidth, innerHeight]; })()
        """) as? [Double] ?? []
        #expect(targetBefore.count == 8)
        let gutters = CGSize(width: max(0, targetBefore[6] - targetBefore[4]),
                             height: max(0, targetBefore[7] - targetBefore[5]))
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#picked", gutters: gutters))
        let state = try await page.evaluateJavaScript("""
        (() => {
          const visible = (selector) => {
            const el = document.querySelector(selector);
            return !!(el && el.getClientRects().length && getComputedStyle(el).visibility === 'visible');
          };
          const r = document.querySelector('#picked').getBoundingClientRect();
          const header = document.querySelector('header');
          const hr = header.getBoundingClientRect();
          const atHeader = document.elementFromPoint(hr.left + 4, hr.top + 4);
          const atFixed = document.elementFromPoint(410, 10);
          return {
            target: visible('#picked'), child: visible('#picked .inside'), header: visible('header'),
            sibling: visible('#sibling'), fixed: visible('#fixed'), footer: visible('footer'),
            bodyBackground: getComputedStyle(document.body).backgroundColor,
            htmlBackground: getComputedStyle(document.documentElement).backgroundColor,
            headerHit: atHeader && atHeader.id,
            fixedHit: atFixed && (atFixed.id || atFixed.localName),
            secretVisibility: getComputedStyle(document.querySelector('#picked #secret')).visibility,
            secretPointer: getComputedStyle(document.querySelector('#picked #secret')).pointerEvents,
            width: r.width, height: r.height, clientWidth: document.documentElement.clientWidth,
            scrollHeight: document.documentElement.scrollHeight,
            inlineStyle: document.documentElement.style.cssText
          };
        })()
        """) as? [String: Any] ?? [:]
        #expect(state["target"] as? Bool == true)
        #expect(state["child"] as? Bool == true)
        #expect(state["header"] as? Bool == false)
        #expect(state["sibling"] as? Bool == false)
        #expect(state["fixed"] as? Bool == false)
        #expect(state["footer"] as? Bool == false)
        #expect((state["bodyBackground"] as? String)?.contains("0, 0, 0, 0") == true || (state["bodyBackground"] as? String) == "transparent")
        #expect((state["htmlBackground"] as? String)?.contains("0, 0, 0, 0") == true || (state["htmlBackground"] as? String) == "transparent")
        #expect(state["headerHit"] as? String != "fixed")
        #expect(state["fixedHit"] as? String != "fixed")
        // Descendants keep the page's own hidden/disabled state rather than being forced visible and clickable.
        #expect(state["secretVisibility"] as? String == "hidden")
        #expect(state["secretPointer"] as? String == "none")
        #expect(abs((state["width"] as? Double ?? 0) - targetBefore[2]) < 0.5)
        #expect(abs((state["height"] as? Double ?? 0) - targetBefore[3]) < 0.5)
        #expect((state["clientWidth"] as? Double) == targetBefore[4])
        // Cleanup puts everything back.
        _ = try await page.runOwnScript(MiniSection.stopGuardScript)
        let restored = try await page.evaluateJavaScript("""
        (() => ['header', '#sibling', '#fixed', 'footer'].every((s) => getComputedStyle(document.querySelector(s)).visibility === 'visible')
             && document.getElementById('zigzag-section-isolation') === null)()
        """) as? Bool
        #expect(restored == true)
    }

    /// The section's ground is the page's as it is now: a page that turns dark takes it along, with the style that
    /// hides the rest of the page left alone.
    @Test func theGroundFollowsThePagesColors() async throws {
        let page = try await loadedPage("""
        <!doctype html><html><head><style>body{margin:0;background:#ffffff;color:#111;transition:background-color .2s}
        .night body{background:#112233;color:#eee}</style></head><body><p id="part">Words</p><p>More</p></body></html>
        """)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#part"))
        func ground() async throws -> String? {
            try await page.evaluateJavaScript("getComputedStyle(document.documentElement).backgroundColor") as? String
        }
        #expect(try await ground() == "rgb(255, 255, 255)")
        _ = try await page.evaluateJavaScript("window.kept = document.getElementById('zigzag-section-isolation'); document.documentElement.className = 'night'; 0")
        for _ in 0..<100 {
            if try await ground() == "rgb(17, 34, 51)" { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(try await ground() == "rgb(17, 34, 51)")
        #expect(try await page.evaluateJavaScript("window.kept !== null && window.kept === document.getElementById('zigzag-section-isolation')") as? Bool == true)
        _ = try await page.runOwnScript(MiniSection.stopGuardScript)
        #expect(try await page.evaluateJavaScript("document.querySelectorAll('style').length") as? Int == 1)
        #expect(try await ground() == "rgba(0, 0, 0, 0)")
    }

    /// A field inside a web component keeps its space and arrows, and a list inside one scrolls with the wheel.
    @Test func webComponentsInASectionKeepTheirKeysAndScrolling() async throws {
        let page = try await loadedPage("""
        <!doctype html><html><body style="margin:0"><div id="part"><div id="host"></div></div><script>
        const root = document.getElementById('host').attachShadow({ mode: 'open' });
        root.innerHTML = '<input id="field"><div id="list" style="height:80px;overflow:auto"><div id="row" style="height:600px">Rows</div></div>';
        </script></body></html>
        """)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#part"))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        let prevented = try await page.evaluateJavaScript("""
        (() => {
          const root = document.getElementById('host').shadowRoot, field = root.getElementById('field');
          field.focus();
          const keys = [' ', 'ArrowDown', 'Home'].map((key) => {
            const event = new KeyboardEvent('keydown', { key: key, bubbles: true, composed: true, cancelable: true });
            field.dispatchEvent(event);
            return event.defaultPrevented;
          });
          const wheel = (dy) => {
            const event = new WheelEvent('wheel', { deltaY: dy, bubbles: true, composed: true, cancelable: true });
            root.getElementById('row').dispatchEvent(event);
            return event.defaultPrevented;
          };
          // Down, the list scrolls; up, it's at its top and the page behind stays put.
          return keys.concat([wheel(40), wheel(-40)]);
        })()
        """) as? [Bool]
        #expect(prevented == [false, false, false, false, true])
    }

    /// Picking goes on as a page rewrites its own address after the #; another page or Esc ends it, its hint with it.
    @Test(arguments: [false, true]) func pickingEndsWithItsPageAndItsHintWithIt(zap: Bool) async throws {
        let server = try LocalPageServer { _, _ in .html("<!doctype html><body><p id='a'>One</p><p>Two</p></body>") }
        defer { server.stop() }
        let start = try await server.start()
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space, isPrivate: true)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        let tab = manager.newTab(url: start, spaceID: space)
        manager.select(tab)
        controller.window?.orderBack(nil)
        for _ in 0..<300 where tab.isLoading || tab.webView?.url == nil { try await Task.sleep(for: .milliseconds(20)) }
        let webView = try #require(tab.webView as? BrowserWebView)
        func begin() { if zap { ZapPicker.start(in: tab, controller: controller) } else { MiniSectionPicker.start(in: webView, browser: controller) } }
        func isPicking() -> Bool { zap ? ZapPicker.current != nil : MiniSectionPicker.current != nil }
        let hint = zap ? ZapPicker.hint : MiniSectionPicker.hint
        func showsHint() -> Bool { controller.root.overlay.subviews.compactMap { $0 as? ToastView }.contains { $0.label.stringValue == hint && !$0.dismissing } }
        defer { ZapPicker.current?.stop(); MiniSectionPicker.current?.stop() }
        begin()
        try #require(isPicking())
        #expect(showsHint())
        _ = try await webView.evaluateJavaScript("history.replaceState(null, '', '#two'); 0")
        for _ in 0..<100 where tab.url?.fragment != "two" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tab.url?.fragment == "two")
        #expect(isPicking(), "the page only named another part of itself")
        _ = try await webView.evaluateJavaScript("history.pushState(null, '', '/elsewhere'); 0")
        for _ in 0..<100 where isPicking() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!isPicking())
        #expect(!showsHint())
        begin()
        #expect(showsHint())
        if zap { ZapPicker.current?.stop() } else { MiniSectionPicker.current?.stop() }
        #expect(!showsHint())
    }

    /// Media outside the picked part is silenced and paused, while media inside it stays live, keeps its controls and
    /// can play; Show the Whole Page removes the guard and puts every media element's own mute state back.
    @Test func theIsolationSilencesMediaOutsideAndKeepsSelectedMediaLive() async throws {
        let page = try await loadedPage(Self.mediaPage)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#player"))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        let initial = try await page.evaluateJavaScript("""
        (() => {
          const inside = document.getElementById('inside');
          const outside = document.getElementById('outside');
          const audio = document.getElementById('outside-audio');
          const hit = document.elementFromPoint(100, 90);
          return {
            insideMuted: inside.muted, outsideMuted: outside.muted, audioMuted: audio.muted,
            insideVisible: getComputedStyle(inside).visibility === 'visible',
            insidePointer: getComputedStyle(inside).pointerEvents,
            outsideVisible: getComputedStyle(outside).visibility === 'visible',
            controls: inside.controls, hit: hit && hit.id
          };
        })()
        """) as? [String: Any] ?? [:]
        #expect(initial["insideMuted"] as? Bool == false)
        #expect(initial["outsideMuted"] as? Bool == true)
        #expect(initial["audioMuted"] as? Bool == true)
        #expect(initial["insideVisible"] as? Bool == true)
        #expect(initial["insidePointer"] as? String == "auto")
        #expect(initial["outsideVisible"] as? Bool == false)
        #expect(initial["controls"] as? Bool == true)
        #expect(initial["hit"] as? String == "inside")
        // A play event on the selected media leaves it unmuted; one outside is muted again, even after the page
        // turns its sound back on, and media the page adds later is caught too.
        let played = try await page.evaluateJavaScript("""
        (() => {
          const inside = document.getElementById('inside');
          inside.muted = false;
          inside.dispatchEvent(new Event('play'));
          const outside = document.getElementById('outside');
          outside.muted = false;
          outside.dispatchEvent(new Event('play'));
          const dynamic = document.createElement('audio');
          dynamic.id = 'dynamic';
          document.body.appendChild(dynamic);
          dynamic.muted = false;
          dynamic.dispatchEvent(new Event('play'));
          const detached = document.createElement('audio');
          detached.id = 'detached';
          document.body.appendChild(detached);
          detached.muted = false;
          detached.dispatchEvent(new Event('play'));
          detached.remove();
          window.__detachedAudio = detached;
          return { inside: inside.muted, outside: outside.muted, dynamic: dynamic.muted };
        })()
        """) as? [String: Any] ?? [:]
        #expect(played["inside"] as? Bool == false)
        #expect(played["outside"] as? Bool == true)
        #expect(played["dynamic"] as? Bool == true)
        _ = try await page.runOwnScript(MiniSection.stopGuardScript)
        let restored = try await page.evaluateJavaScript("""
        (() => ({
          inside: document.getElementById('inside').muted,
          outside: document.getElementById('outside').muted,
          audio: document.getElementById('outside-audio').muted,
          dynamic: document.getElementById('dynamic').muted,
          detached: window.__detachedAudio ? window.__detachedAudio.muted : null,
          outsideVisible: getComputedStyle(document.getElementById('outside')).visibility === 'visible',
          guarded: document.getElementById('zigzag-section-isolation') !== null
        }))()
        """) as? [String: Any] ?? [:]
        #expect(restored["inside"] as? Bool == false)
        #expect(restored["outside"] as? Bool == false)
        #expect(restored["audio"] as? Bool == true)
        #expect(restored["dynamic"] as? Bool == false)
        #expect(restored["detached"] as? Bool == false)
        #expect(restored["outsideVisible"] as? Bool == true)
        #expect(restored["guarded"] as? Bool == false)
    }

    /// Keyboard controls stay with focused controls while section scrolling is scoped to the section: arrows with no
    /// inner scroller are prevented without moving the page or asking the Mini to scroll a crop; a scrollable target
    /// or descendant scrolls natively; a focused video, button or editable field keeps its keys. Repeated keys reuse
    /// the found inner scroller instead of restyling every descendant, and newly added scrollable descendants are seen.
    @Test func theIsolationKeepsKeyboardControlsAndScopesScrolling() async throws {
        let page = try await loadedPage(Self.keyboardPage)
        let focusedOutsideBefore = try await page.evaluateJavaScript("""
        (() => { const field = document.getElementById('outside-field'); field.focus(); return document.activeElement === field; })()
        """) as? Bool
        #expect(focusedOutsideBefore == true)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#section"))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        let outsideBlurred = try await page.evaluateJavaScript("document.activeElement !== document.getElementById('outside-field')") as? Bool
        #expect(outsideBlurred == true)
        // No inner scroller: the arrow is prevented on the page and there is no crop scroller to move.
        let locked = try await page.evaluateJavaScript("""
        (() => {
          const before = window.scrollY;
          const event = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
          window.dispatchEvent(event);
          return [event.defaultPrevented, window.scrollY - before];
        })()
        """) as? [Any] ?? []
        #expect(locked.first as? Bool == true)
        #expect((locked.last as? NSNumber)?.doubleValue ?? 1 == 0)
        // With a scrollable target, the arrow scrolls it directly.
        let inner = try await page.evaluateJavaScript("""
        (() => {
          const section = document.getElementById('section');
          section.style.overflow = 'auto';
          section.scrollTop = 0;
          const event = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
          window.dispatchEvent(event);
          return { prevented: event.defaultPrevented, top: section.scrollTop };
        })()
        """) as? [String: Any] ?? [:]
        #expect(inner["prevented"] as? Bool == true)
        #expect((inner["top"] as? NSNumber)?.doubleValue ?? 0 > 20)
        // A focused video owns its arrows and space bar (its controls and playback keys), and a focused button owns
        // space; an editable field owns arrows too.
        let controlled = try await page.evaluateJavaScript("""
        (() => {
          const section = document.getElementById('section');
          const results = {};
          const press = (element, key) => {
            const event = new KeyboardEvent('keydown', { key: key, bubbles: true, cancelable: true });
            element.dispatchEvent(event);
            return event.defaultPrevented;
          };
          const video = document.getElementById('video');
          video.focus();
          section.scrollTop = 0;
          results.videoFocused = document.activeElement === video;
          results.videoDown = press(video, 'ArrowDown');
          results.videoSpace = press(video, ' ');
          results.videoTop = section.scrollTop;
          const button = document.getElementById('button');
          button.focus();
          section.scrollTop = 0;
          results.buttonFocused = document.activeElement === button;
          results.buttonSpace = press(button, ' ');
          results.buttonTop = section.scrollTop;
          const editable = document.getElementById('editable');
          editable.focus();
          section.scrollTop = 0;
          results.editableFocused = document.activeElement === editable;
          results.editableDown = press(editable, 'ArrowDown');
          results.editableTop = section.scrollTop;
          // A key event aimed at a control outside the section (hidden and non-interactive) still scrolls the
          // section's own scroller, never the page; the focused field above must have been released first.
          if (document.activeElement && document.activeElement.blur) { document.activeElement.blur(); }
          const outside = document.getElementById('outside-field');
          const outsideEvent = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
          outside.dispatchEvent(outsideEvent);
          results.outsideDown = outsideEvent.defaultPrevented;
          results.outsideTop = section.scrollTop;
          return results;
        })()
        """) as? [String: Any] ?? [:]
        let outsideState = controlled
        #expect(controlled["videoFocused"] as? Bool == true)
        #expect(controlled["videoDown"] as? Bool == false)
        #expect(controlled["videoSpace"] as? Bool == false)
        #expect((controlled["videoTop"] as? NSNumber)?.doubleValue == 0)
        #expect(controlled["buttonFocused"] as? Bool == true)
        #expect(controlled["buttonSpace"] as? Bool == false)
        #expect((controlled["buttonTop"] as? NSNumber)?.doubleValue == 0)
        #expect(controlled["editableFocused"] as? Bool == true)
        #expect(controlled["editableDown"] as? Bool == false)
        #expect((controlled["editableTop"] as? NSNumber)?.doubleValue == 0)
        #expect(outsideState["outsideDown"] as? Bool == true)
        #expect((outsideState["outsideTop"] as? NSNumber)?.doubleValue ?? 0 > 0)
        // Repeated keys reuse the same scroller without restyling every descendant, and a newly added scroller is
        // still discovered after the DOM changes.
        _ = try await page.evaluateJavaScript("""
        (() => {
          const section = document.getElementById('section');
          section.style.overflow = '';
          section.scrollTop = 0;
          for (let i = 0; i < 12; i++) {
            const filler = document.createElement('div');
            filler.textContent = 'Filler';
            section.appendChild(filler);
          }
        })()
        """)
        try await Task.sleep(for: .milliseconds(50))
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#section"))
        _ = try await page.runOwnScript("""
        (() => {
          window.__zzStyles = 0;
          window.__zzGetStyle = window.getComputedStyle;
          window.getComputedStyle = function (element, pseudo) {
            window.__zzStyles += 1;
            return window.__zzGetStyle.call(window, element, pseudo);
          };
        })(); 0
        """)
        let press = """
        (() => {
          const event = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
          window.dispatchEvent(event);
          return event.defaultPrevented;
        })()
        """
        _ = try await page.evaluateJavaScript(press)
        try await Task.sleep(for: .milliseconds(20))
        let firstPress = try #require(try await page.runOwnScript("window.__zzStyles") as? NSNumber).intValue
        #expect(firstPress > 0)
        _ = try await page.evaluateJavaScript(press)
        try await Task.sleep(for: .milliseconds(20))
        let secondPress = try #require(try await page.runOwnScript("window.__zzStyles") as? NSNumber).intValue
        #expect(secondPress - firstPress <= 1, "each key press restyled the whole section again: \(firstPress) → \(secondPress)")
        _ = try await page.evaluateJavaScript("""
        (() => {
          const scroller = document.createElement('div');
          scroller.id = 'newscroll';
          scroller.style.cssText = 'height: 40px; overflow: auto';
          const inside = document.createElement('div');
          inside.style.height = '200px';
          scroller.appendChild(inside);
          document.getElementById('section').appendChild(scroller);
        })()
        """)
        try await Task.sleep(for: .milliseconds(80))
        let newScroller = try await page.evaluateJavaScript("""
        (() => {
          const event = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
          window.dispatchEvent(event);
          return document.getElementById('newscroll').scrollTop;
        })()
        """) as? Double ?? 0
        #expect(newScroller > 0)
    }

    /// Unrelated page mutations do not make the isolation script query the whole document; replacing the target
    /// still finds and isolates the replacement.
    @Test func theIsolationDoesNotQueryTheWholePageForUnrelatedChanges() async throws {
        let page = try await loadedPage(Self.isolationPage)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#picked"))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        _ = try await page.runOwnScript("""
        (() => {
          window.__zzQuerySelector = document.querySelector;
          document.querySelector = function (selector) {
            window.__zzQueries += 1;
            return window.__zzQuerySelector.call(document, selector);
          };
          window.__zzQueries = 0;
          document.querySelector('#picked');
        })(); 0
        """)
        let sanity = try #require(try await page.runOwnScript("window.__zzQueries") as? NSNumber).intValue
        #expect(sanity >= 1)
        _ = try await page.runOwnScript("window.__zzQueries = 0; 0")
        for _ in 0..<5 {
            _ = try await page.evaluateJavaScript("document.body.appendChild(document.createElement('div')); 0")
            try await Task.sleep(for: .milliseconds(20))
        }
        let unrelated = try #require(try await page.runOwnScript("window.__zzQueries") as? NSNumber).intValue
        #expect(unrelated == 0, "unrelated mutations ran \(unrelated) whole-page selector queries")
        for _ in 0..<5 {
            _ = try await page.evaluateJavaScript("document.body.setAttribute('data-noise', String(Math.random())); 0")
            try await Task.sleep(for: .milliseconds(20))
        }
        let attributed = try #require(try await page.runOwnScript("window.__zzQueries") as? NSNumber).intValue
        #expect(attributed == 0, "unrelated attribute mutations ran \(attributed) whole-page selector queries")
        _ = try await page.evaluateJavaScript("""
        (() => {
          const old = document.getElementById('picked');
          const next = old.cloneNode(true);
          old.parentNode.replaceChild(next, old);
        })()
        """)
        var replaced = false
        for _ in 0..<100 {
            let isolated = try await page.evaluateJavaScript("""
            (() => {
              const next = document.getElementById('picked');
              const marked = Array.from(next.attributes).some((attribute) => attribute.name.startsWith('data-zzs-'));
              return marked && getComputedStyle(next).visibility === 'visible'
                  && getComputedStyle(document.getElementById('header')).visibility === 'hidden';
            })()
            """) as? Bool
            if isolated == true { replaced = true; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(replaced)
    }

    /// Touch moves obey the same ownership as wheel and keyboard: without an inner scroller they are prevented and
    /// never move the page or post to the Mini (there is no crop scroller); over one that can consume the move they
    /// are left to WebKit natively.
    @Test func touchMovesRouteBetweenTheSectionAndItsOwnScrollers() async throws {
        let page = try await loadedPage("""
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; }
        #section { width: 300px; height: 200px; background: #eee; }
        #content { width: 600px; height: 600px; background: #cfe; }
        </style></head><body><div id="section"><div id="content"></div></div><footer style="height: 800px"></footer></body></html>
        """)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#section"))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        let locked = try await page.runOwnScript("""
        (() => {
          const touch = (el, type, x, y) => {
            const event = new Event(type, { bubbles: true, cancelable: true });
            if (type === 'touchstart' || type === 'touchmove') {
              Object.defineProperty(event, 'touches', { value: [{ clientX: x, clientY: y }] });
            }
            el.dispatchEvent(event);
            return event;
          };
          const section = document.getElementById('section');
          const before = window.scrollY;
          touch(section, 'touchstart', 10, 30);
          const move = touch(section, 'touchmove', 10, 10);
          return [move.defaultPrevented, window.scrollY - before];
        })()
        """) as? [Any] ?? []
        #expect(locked.first as? Bool == true)
        #expect((locked.last as? NSNumber)?.doubleValue ?? 1 == 0)
        // The section can now scroll itself: WebKit keeps the native touch scroll.
        let inner = try await page.runOwnScript("""
        (() => {
          const touch = (el, type, x, y) => {
            const event = new Event(type, { bubbles: true, cancelable: true });
            if (type === 'touchstart' || type === 'touchmove') {
              Object.defineProperty(event, 'touches', { value: [{ clientX: x, clientY: y }] });
            }
            el.dispatchEvent(event);
            return event;
          };
          const section = document.getElementById('section');
          section.style.overflow = 'auto';
          section.scrollTop = 0;
          touch(section, 'touchstart', 10, 30);
          const move = touch(section, 'touchmove', 10, 10);
          return move.defaultPrevented;
        })()
        """) as? Bool
        #expect(inner == false)
    }

    /// Placement uses an instant scroll (a page's smooth scroll CSS cannot animate it), scrolls ancestors as well as
    /// the document, sets the picked element's own scroll to its top-left initially, and measures its viewport box in
    /// the same step.
    @Test func placementScrollsInstantlyAndMeasuresInOneStep() async throws {
        let page = try await loadedPage(Self.nestedScrollerPage)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#picked"))
        _ = try await page.runOwnScript("""
        document.querySelector('#picked').scrollTop = 80;
        document.querySelector('#picked').scrollLeft = 40;
        """)
        let answer = try await page.runOwnScript(MiniSection.placeScript(for: "#picked", resetScroll: true))
        let box = try #require(MiniSection.viewportPlace(answer))
        #expect(abs(box.minX) < 1, "left \(box.minX)")
        #expect(abs(box.minY) < 1, "top \(box.minY)")
        #expect(abs(box.width - 320) < 1 && abs(box.height - 240) < 1)
        let inner = try await page.evaluateJavaScript("""
        (() => [document.querySelector('#picked').scrollTop, document.querySelector('#picked').scrollLeft,
                document.querySelector('#outer').scrollTop, window.scrollY])()
        """) as? [Double] ?? []
        #expect(inner.count == 4)
        #expect(inner[0] == 0 && inner[1] == 0)
        // The ancestor scroller was scrolled to reveal the element; the page's smooth scroll CSS did not animate.
        #expect(inner[2] > 400)
    }

    /// An anchor on the same page keeps the section; another page doesn't.
    @Test func anAnchorKeepsTheSection() throws {
        let page = try #require(URL(string: "https://recipe.test/supper"))
        #expect(MiniWindowController.samePage(page, try #require(URL(string: "https://recipe.test/supper#ingredients"))))
        #expect(!MiniWindowController.samePage(page, try #require(URL(string: "https://recipe.test/lunch"))))
    }

    /// The picker tells the Mini the page's layout viewport as well as the element: the copy can lay the page out at
    /// the source width rather than at whatever size the Mini window happens to be, so a responsive section keeps its
    /// shape and the window locks to it.
    @Test func thePickerReportsTheSourceViewport() async throws {
        let recorder = PickerMessageRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: MiniSectionPicker.messageName)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: MiniSectionPicker.messageName) }
        let page = try await loadedPage(Self.pickerPage, size: CGSize(width: 700, height: 500), configuration: configuration)
        _ = try await page.evaluateJavaScript("""
        (() => {
          Object.defineProperty(document.documentElement, 'clientWidth', { configurable: true, get() { return 683; } });
          Object.defineProperty(document.documentElement, 'clientHeight', { configurable: true, get() { return 483; } });
        })()
        """)
        let viewport = try await page.evaluateJavaScript("""
        [innerWidth, innerHeight, document.documentElement.clientWidth, document.documentElement.clientHeight]
        """) as? [Double] ?? []
        #expect(viewport.count == 4)
        #expect(viewport[2] < viewport[0], "always-visible scrollbar did not take room: \(viewport)")
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: MiniSectionPicker.hint,
                                                                     message: MiniSectionPicker.messageName, section: true))
        defer { _ = page.evaluateJavaScript("window.__zigzagZap && window.__zigzagZap.stop()") }
        _ = try await page.evaluateJavaScript("window.__zigzagZap.pick(document.querySelector('#picker-line'))")
        for _ in 0..<100 where recorder.messages.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let body = try #require(recorder.messages.first)
        let width = (body["viewportWidth"] as? NSNumber)?.doubleValue
        let height = (body["viewportHeight"] as? NSNumber)?.doubleValue
        #expect(width != nil && height != nil)
        #expect(abs((width ?? 0) - viewport[0]) < 0.5 && abs((height ?? 0) - viewport[1]) < 0.5)
        let picked = try #require(MiniSection.section(in: body))
        #expect(picked.viewport == CGSize(width: viewport[0], height: viewport[1]))
        #expect(picked.gutters == CGSize(width: viewport[0] - viewport[2], height: viewport[1] - viewport[3]))
    }

    /// Open Section and Zap Element share one overlay, each with its own message and click meaning; the section picker
    /// walks an inline element out to its block.
    @Test func thePickerNamesItsHandlerAndWalksToTheBlock() {
        let section = PageBoosts.pickerSource(accent: "#000000", hint: "Pick",
                                              message: MiniSectionPicker.messageName, section: true)
        #expect(section.contains(#"messageHandlers["zigzagSection"]"#))
        #expect(section.contains("section = true"))
        #expect(section.contains("getComputedStyle(element).display === 'inline'"))
        #expect(section.contains("getElementById") || section.contains("getBoundingClientRect"))
        #expect(section.contains("window.ZigzagSectionSelector"))
        #expect(!section.contains("window.ZigzagBoostSelector ="))
        #expect(!section.contains("window.ZigzagBoostName ="))
        let zap = PageBoosts.pickerSource(accent: "#000000", hint: "Zap")
        #expect(zap.contains(#"messageHandlers["zigzagZap"]"#))
        #expect(zap.contains("section = false"))
        #expect(zap.contains("window.ZigzagBoostSelector ="))
        #expect(!zap.contains("window.ZigzagSectionSelector ="))
    }

    /// A sidebar entry nested deep inside generated, unstyled wrappers still gets a selector that resolves to it,
    /// and the native point pick chooses it directly rather than following the sidebar's link.
    @Test func thePickerFindsAnEntryDeepInsideASidebar() async throws {
        let recorder = PickerMessageRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: MiniSectionPicker.messageName)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: MiniSectionPicker.messageName) }
        let page = try await loadedPage(Self.sidebarPage, size: CGSize(width: 800, height: 600), configuration: configuration)
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: MiniSectionPicker.hint,
                                                                     message: MiniSectionPicker.messageName, section: true))
        defer { _ = page.evaluateJavaScript("window.__zigzagZap && window.__zigzagZap.stop()") }
        let size = try await page.evaluateJavaScript("""
        (() => {
          const entry = document.querySelector('ytd-guide-entry-renderer[data-side="home"]');
          const r = entry.getBoundingClientRect();
          window.__zigzagZap.pickAt(r.left + 100, r.top + 24);
          return [r.width, r.height];
        })()
        """) as? [Double] ?? []
        #expect(size.count == 2 && abs(size[0] - 240) < 1 && abs(size[1] - 48) < 1)
        for _ in 0..<100 where recorder.messages.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let body = try #require(recorder.messages.first)
        let picked = try #require(MiniSection.section(in: body))
        #expect(abs(picked.size.width - 240) < 1 && abs(picked.size.height - 48) < 1)
        let selector = PageFilters.jsString(picked.selector)
        let resolved = try await page.evaluateJavaScript("""
        (() => document.querySelector(\(selector)) === document.querySelector('ytd-guide-entry-renderer[data-side="home"]'))()
        """) as? Bool
        #expect(resolved == true)
    }

    /// A click on a transparent overlay or wrapper with the same box as its block picks the outermost of them, not
    /// the click target; a parent with a different box stops the walk.
    @Test func thePickerGrowsToTheOutermostBlockWithTheSameBox() async throws {
        let recorder = PickerMessageRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: MiniSectionPicker.messageName)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: MiniSectionPicker.messageName) }
        let page = try await loadedPage("""
        <!doctype html><html><body style="margin:0">
        <main style="padding:40px"><div id="card" style="width:400px;height:300px"><div class="wrap">
        <a class="overlay" href="#" style="display:block;height:300px"></a></div></div></main>
        </body></html>
        """, size: CGSize(width: 800, height: 600), configuration: configuration)
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: MiniSectionPicker.hint,
                                                                     message: MiniSectionPicker.messageName, section: true))
        defer { _ = page.evaluateJavaScript("window.__zigzagZap && window.__zigzagZap.stop()") }
        _ = try await page.evaluateJavaScript("window.__zigzagZap.pickAt(200, 150); 0")
        for _ in 0..<100 where recorder.messages.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let body = try #require(recorder.messages.first)
        let picked = try #require(MiniSection.section(in: body))
        let selector = PageFilters.jsString(picked.selector)
        let resolved = try await page.evaluateJavaScript("""
        (() => document.querySelector(\(selector)) === document.getElementById('card'))()
        """) as? Bool
        #expect(resolved == true, "picked \(picked.selector)")
    }

    /// On a real two-column recipe page, the picker outlines the ingredients box, the layout keeps the columns side by
    /// side while the section is magnified, and scrolling by the answer puts the box at the view's top left. This is
    /// the failure the review saw with pageZoom, which stacked the columns and left the box far below the view.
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
        let place = try #require(MiniSection.place(try await page.evaluateJavaScript(MiniSection.layoutScript(for: picked.selector))))
        #expect(abs(place.width - 300) < 1 && abs(place.height - 400) < 1)
        #expect(before.articleTop == before.asideTop)
        #expect(before.articleWidth == 600 && before.asideWidth == 300)
        #expect(page.pageZoom == 1)
        // Magnification scales what is drawn, not the page's layout.
        page.magnification = 1.5
        let after = try await layout(of: page)
        #expect(after.articleTop == before.articleTop)
        #expect(after.asideTop == before.asideTop)
        #expect(after.articleWidth == before.articleWidth)
        #expect(after.asideWidth == before.asideWidth)
        #expect(page.pageZoom == 1)
        // The page's own scroll coordinates still put the box at the view's top left.
        _ = try await page.evaluateJavaScript("window.scrollTo(\(place.minX), \(place.minY))")
        let shown = try await viewportRect(of: page, selector: "#ingredients")
        #expect(abs(shown.minX) < 1, "the box's left is at the view's left, not \(shown.minX)")
        #expect(abs(shown.minY) < 1, "the box's top is at the view's top, not \(shown.minY)")
        #expect(abs(shown.width - 300) < 1 && abs(shown.height - 400) < 1)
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

    /// A frame keeps the pointer's moves to itself, so it's outlined as the pointer comes onto it, not whatever was
    /// crossed before (#1057). Its clicks are taken before they reach the page, so it isn't covered.
    @Test func thePickerOutlinesAFrameThePointerComesOnto() async throws {
        let page = try await loadedPage("""
        <!doctype html><html><body style="margin:0"><p id="text" style="margin:0;height:60px">Text</p>
        <iframe id="video" style="display:block;border:0;width:300px;height:140px" srcdoc="Video"></iframe></body></html>
        """, size: CGSize(width: 800, height: 600))
        _ = try await page.evaluateJavaScript(PageBoosts.pickerSource(accent: "#000000", hint: "Pick",
                                                                     message: MiniSectionPicker.messageName, section: true))
        defer { _ = page.evaluateJavaScript("window.__zigzagZap && window.__zigzagZap.stop()") }
        let outlined = try await page.evaluateJavaScript("""
        (() => {
          const point = (event, x, y) => document.elementFromPoint(x, y)
            .dispatchEvent(new MouseEvent(event, { clientX: x, clientY: y, bubbles: true, composed: true }));
          point('mousemove', 20, 20);
          const before = window.__zigzagZap.target().id;
          point('mouseover', 100, 120);
          return [before, window.__zigzagZap.target().id, document.elementFromPoint(100, 120).id];
        })()
        """) as? [String]
        #expect(outlined == ["text", "video", "video"])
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

    /// A page with things outside the picked part that must not paint or intercept input: a header, a fixed overlay,
    /// a sibling and a footer, on a dark page background.
    static let isolationPage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    html, body { margin: 0; background: rgb(1, 2, 3); font: 16px sans-serif; }
    header { height: 60px; background: #c00; }
    #fixed { position: fixed; left: 400px; top: 0; width: 200px; height: 100px; background: #0c0; z-index: 99; }
    #sibling { height: 300px; background: #fc0; }
    #picked { width: 320px; height: 240px; background: #eee; overflow: auto; }
    #picked .inside { width: 700px; height: 900px; background: #cfe; }
    footer { height: 900px; background: #00c; }
    </style></head><body>\
    <header id="header">Header</header><div id="fixed">Fixed</div><div id="sibling">Sibling</div>\
    <div id="picked"><div class="inside">Inside</div><span id="secret" style="visibility: hidden; pointer-events: none">Secret</span></div><footer id="footer">Footer</footer></body></html>
    """

    /// A YouTube-like fixed sidebar with entries inside deep, generated wrappers.
    private static let sidebarPage: String = {
        let wrappers = String(repeating: #"<div style="display: contents">"#, count: 13)
        let closes = String(repeating: "</div>", count: 13)
        return """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; }
        #sidebar { position: fixed; left: 0; top: 0; width: 240px; height: 500px; overflow-y: auto; background: #111; }
        #sidebar a { color: #fff; text-decoration: none; }
        </style></head><body><div id="sidebar"><nav id="guide">\(wrappers)\
        <ytd-guide-entry-renderer data-side="home" style="display: block; width: 240px; height: 48px">\
        <a href="/"><span>Home</span></a></ytd-guide-entry-renderer>\(closes)\
        <ytd-guide-entry-renderer style="display: block; width: 240px; height: 48px">\
        <a href="/shorts"><span>Shorts</span></a></ytd-guide-entry-renderer></nav></div></body></html>
        """
    }()

    /// A picked player with its own video, and outside video and audio that must not play sound.
    private static let mediaPage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    html, body { margin: 0; background: #111; }
    #player { width: 320px; height: 180px; }
    #player video { display: block; width: 320px; height: 180px; }
    #outside { display: block; width: 320px; height: 180px; }
    </style></head><body><div id="player"><video id="inside" controls tabindex="0"></video></div>\
    <video id="outside" tabindex="0"></video><audio id="outside-audio" muted></audio></body></html>
    """

    /// Text, media and controls under a section that can become a scroller.
    private static let keyboardPage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    html, body { margin: 0; }
    #section { width: 300px; height: 200px; background: #eee; }
    #tall { height: 800px; }
    video, button, input, #editable { display: block; }
    </style></head><body><div id="section"><div id="tall">Long</div>\
    <video id="video" controls tabindex="0"></video><button id="button">Play</button>\
    <input id="field"><div id="editable" contenteditable="true">Edit</div></div>\
    <input id="outside-field" aria-label="Outside"><footer style="height: 500px"></footer></body></html>
    """

    /// A smooth-scrolling page where the picked part is inside an ancestor style overflow:auto scroller and can
    /// itself scroll both ways.
    static let nestedScrollerPage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    html { scroll-behavior: smooth; }
    body { margin: 0; }
    #outer { height: 300px; overflow: auto; }
    #outer .before { height: 800px; background: #ddd; }
    #outer .after { height: 800px; background: #ddd; }
    #picked { width: 320px; height: 240px; overflow: auto; background: #eee; box-sizing: border-box; }
    #picked .content { width: 800px; height: 1000px; background: #cfe; }
    #tail { height: 1200px; }
    </style></head><body><div id="outer"><div class="before"></div>\
    <div id="picked"><div class="content"></div></div><div class="after"></div></div><div id="tail"></div></body></html>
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
          const found = (window.ZigzagSectionSelector || window.ZigzagBoostSelector)(target);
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
