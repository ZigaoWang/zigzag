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

/// Taking part of a page into Zigzag Mini (#784): the element is followed by a selector and scaled by magnification, so
/// a responsive page isn't laid out again under it.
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

    /// The window opens at the element's natural size (1:1), growing a narrow element only to the minimum readable
    /// width. A larger element is not shrunk to fit: the room is capped to the fixed desktop/screen room and the Mini
    /// is a scroller.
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
        let huge = MiniSection.windowSize(for: CGSize(width: 3000, height: 3000))
        #expect(abs(huge.width - 900) < 0.01)
        #expect(abs(huge.height - (720 + strip)) < 0.01)
        let screen = CGSize(width: 600, height: 500)
        let onScreen = MiniSection.windowSize(for: CGSize(width: 3000, height: 3000), on: screen)
        #expect(abs(onScreen.width - 600) < 0.01)
        #expect(abs(onScreen.height - 500) < 0.01)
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

    /// The strict crop fills the room: there are no bars to center a smaller box in and no edge to pin an oversized
    /// one to. The fixed-layout holder is the source viewport's size (not the room's), offset so the measured
    /// element's box meets the clip's top-left and fills the room exactly.
    @Test func theElementBoxFillsTheClipAndTheHolderKeepsTheSourceLayout() {
        let layoutSize = CGSize(width: 1000, height: 800)
        let crop = MiniSectionCrop(element: CGRect(x: 40, y: 120, width: 300, height: 200), scale: 2)
        let content = NSRect(x: 10, y: 20, width: 600, height: 400)
        let layout = PageCardView.sectionCropLayout(crop: crop, layoutSize: layoutSize, in: content)
        // The clip is the whole room, never centered or capped around the element.
        #expect(layout.frame == content)
        #expect(layout.holder.size == layoutSize)
        // The holder is offset in the clip's local coordinates so the measured element's top-left is at the clip's
        // top-left. Y is measured from the bottom in the holder's unflipped AppKit coordinates.
        #expect(layout.holder.origin == NSPoint(x: -80, y: content.height - layoutSize.height + 240))
        let elementLeft = layout.holder.minX + crop.element.minX * crop.scale
        let elementTop = layout.holder.minY + layoutSize.height - crop.element.minY * crop.scale
        let elementBottom = elementTop - crop.element.height * crop.scale
        #expect(abs(elementLeft) < 0.001)
        #expect(abs(elementTop - layout.frame.height) < 0.001)
        #expect(abs(elementBottom) < 0.001)
        #expect(abs(crop.element.width * crop.scale - layout.frame.width) < 0.001)
        #expect(abs(crop.element.height * crop.scale - layout.frame.height) < 0.001)
    }

    /// Opening uses the element's natural 1:1 scale (growing only a narrow one to the minimum width), and its room is
    /// capped to the fixed desktop/screen room. The captured layout viewport no longer caps or shrinks it: the web
    /// view's painted frame grows via `pageZoom` while the CSS layout stays fixed, so a tall or wide target opens as
    /// a scroller instead of losing part of itself or shrinking.
    @Test func theOpeningIsNotLimitedToTheCapturedLayoutViewport() {
        let strip = Tokens.Metric.miniStripHeight
        let layout = CGSize(width: 800, height: 600)
        let tall = MiniSection.opening(for: CGSize(width: 300, height: 3000), layout: layout)
        #expect(abs(tall.scale - 1.2) < 0.001)
        #expect(abs(tall.size.width - 360) < 0.5)
        #expect(abs(tall.size.height - (720 + strip)) < 0.5)
        let wide = MiniSection.opening(for: CGSize(width: 3000, height: 300), layout: layout)
        #expect(abs(wide.scale - 1) < 0.001)
        #expect(abs(wide.size.width - 900) < 0.5)
        #expect(abs(wide.size.height - (300 + strip)) < 0.5)
        let fallback = MiniSection.opening(for: CGSize(width: 3000, height: 3000))
        #expect(abs(fallback.scale - 1) < 0.001)
        #expect(abs(fallback.size.width - 900) < 0.5)
        #expect(abs(fallback.size.height - (720 + strip)) < 0.5)
        // A smaller captured layout doesn't cap it either: the painted frame covers the whole layout.
        #expect(tall == MiniSection.opening(for: CGSize(width: 300, height: 3000), layout: CGSize(width: 200, height: 100)))
        #expect(MiniSection.frameScale(layout: layout, element: CGSize(width: 3000, height: 3000), scale: 1,
                                       room: CGSize(width: 900, height: 720)) > 1)
    }

    /// A wide, short element's minimum window never exceeds its opening frame, so the window never opens below its
    /// own minimum and Zoom Out never grows it.
    @Test func theMinimumWindowNeverExceedsTheOpening() {
        for size in [CGSize(width: 1200, height: 50), CGSize(width: 100, height: 3000), CGSize(width: 320, height: 240)] {
            let opening = MiniSection.opening(for: size, layout: MiniSection.layoutViewport(for: size, viewport: nil))
            let minimum = MiniSection.minimumWindowSize(for: size, layout: MiniSection.layoutViewport(for: size, viewport: nil))
            #expect(minimum.width <= opening.size.width + 0.5, "\(size): min \(minimum) > opening \(opening.size)")
            #expect(minimum.height <= opening.size.height + 0.5, "\(size): min \(minimum) > opening \(opening.size)")
        }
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

    /// A tall element doesn't shrink the clip or center itself: the clip still fills the room, the holder is the fixed
    /// layout viewport scaled by the painted-frame scale so the whole element at its scale is inside the web view,
    /// and the element's top-left meets the clip's top-left; anything beyond the room is cropped by the clip rather
    /// than resizing the web view to the element or reflowing the page.
    @Test func aTallElementKeepsItsTopLeftAndTheHolderKeepsTheFixedLayout() {
        let layoutSize = CGSize(width: 1200, height: 768)
        let element = CGRect(x: 0, y: 0, width: 1200, height: 3000)
        let crop = MiniSectionCrop(element: element, scale: 0.5)
        let content = NSRect(x: 0, y: 0, width: 400, height: 500)
        let layout = PageCardView.sectionCropLayout(crop: crop, layoutSize: layoutSize, in: content)
        #expect(layout.frame == content)
        let frameScale = MiniSection.frameScale(layout: layoutSize, element: element, scale: 0.5, room: content.size)
        #expect(frameScale > 1)
        #expect(abs(layout.holder.width - layoutSize.width * frameScale) < 0.001)
        #expect(abs(layout.holder.height - layoutSize.height * frameScale) < 0.001)
        #expect(layout.holder.minX == 0)
        let elementTop = layout.holder.minY + layout.holder.height - element.minY * crop.scale
        let elementBottom = elementTop - element.height * crop.scale
        #expect(abs(elementTop - layout.frame.height) < 0.001)
        #expect(elementBottom < layout.frame.minY)
        // The holder covers the whole clip so the visible part of the element is painted.
        #expect(layout.holder.minY <= 0.001 && layout.holder.maxY >= content.height - 0.001)
    }

    /// Scrolling into a tall element moves the holder up in the clip so lower content shows, while the fixed layout
    /// stays inside the web view: the painted-frame scale covers the element's measured origin and full extent.
    @Test func theSectionCropScrollsWithoutLeavingThePaintedFrame() {
        let layoutSize = CGSize(width: 800, height: 600)
        let element = CGRect(x: 0, y: 0, width: 300, height: 3000)
        let content = NSRect(x: 0, y: 0, width: 360, height: 720)
        let top = MiniSectionCrop(element: element, scale: 1.2)
        let down = MiniSectionCrop(element: element, scale: 1.2, scroll: CGPoint(x: 0, y: 2400))
        let topLayout = PageCardView.sectionCropLayout(crop: top, layoutSize: layoutSize, in: content)
        let downLayout = PageCardView.sectionCropLayout(crop: down, layoutSize: layoutSize, in: content)
        let q = MiniSection.frameScale(layout: layoutSize, element: element, scale: 1.2, room: content.size)
        #expect(abs(q - 6) < 0.001)
        #expect(abs(topLayout.holder.height - layoutSize.height * q) < 0.001)
        #expect(abs((downLayout.holder.minY - topLayout.holder.minY) - 2400 * 1.2) < 0.001)
        // The holder contains the clip at the top and at the bottom of the element.
        for layout in [topLayout, downLayout] {
            #expect(layout.holder.minY <= 0.001 && layout.holder.maxY >= content.height - 0.001)
        }
        let elementTop = downLayout.holder.minY + downLayout.holder.height - element.minY * 1.2
        let elementBottom = elementTop - element.height * 1.2
        #expect(abs(elementTop - (content.height + 2400 * 1.2)) < 0.001)
        #expect(abs(elementBottom) < 0.001)
        // An element near the layout's bottom (clamped there by the page) still sizes the frame to cover its bottom.
        let bottomElement = CGRect(x: 0, y: 500, width: 300, height: 100)
        let bottomCrop = MiniSectionCrop(element: bottomElement, scale: 1.2)
        let bottomContent = NSRect(x: 0, y: 0, width: 360, height: 120)
        let bottomLayout = PageCardView.sectionCropLayout(crop: bottomCrop, layoutSize: layoutSize, in: bottomContent)
        let bottomScale = MiniSection.frameScale(layout: layoutSize, element: bottomElement, scale: 1.2, room: bottomContent.size)
        #expect(abs(bottomScale - 1.2) < 0.001)
        #expect(abs(bottomLayout.holder.height - layoutSize.height * 1.2) < 0.001)
        #expect(bottomLayout.holder.minY <= 0.001 && bottomLayout.holder.maxY >= 120 - 0.001)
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

    /// Without a captured source viewport, a section lays its page out at a fixed desktop box at least as large as
    /// the element, never at the Mini window's changing size.
    @Test func aSectionWithoutACapturedViewportHasAFixedLayoutBox() {
        let small = MiniSection(selector: "#a", size: CGSize(width: 300, height: 200))
        #expect(small.layoutViewport == CGSize(width: 1024, height: 768))
        let tall = MiniSection(selector: "#a", size: CGSize(width: 300, height: 3000))
        #expect(tall.layoutViewport == CGSize(width: 1024, height: 3000))
        let captured = MiniSection(selector: "#a", size: CGSize(width: 300, height: 200), viewport: CGSize(width: 700, height: 500))
        #expect(captured.layoutViewport == CGSize(width: 700, height: 500))
        let picked = try? #require(MiniSection.section(in: ["section": "#a", "width": 300, "height": 200,
                                                            "viewportWidth": 700, "viewportHeight": 500]))
        #expect(picked?.viewport == CGSize(width: 700, height: 500))
    }

    /// In-place isolation hides everything except the picked element and its descendants while preserving layout,
    /// scroll positions and scripts; cleanup restores the page.
    @Test func thePickedElementIsIsolatedInPlaceAndRestored() async throws {
        let page = try await loadedPage(Self.isolationPage)
        let targetBefore = try await page.evaluateJavaScript("""
        (() => { const r = document.querySelector('#picked').getBoundingClientRect();
                 return [r.left, r.top, r.width, r.height, document.documentElement.clientWidth]; })()
        """) as? [Double] ?? []
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#picked"))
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

    /// Keyboard scrolling is scoped to the section, while a focused video, button or editable control keeps its own
    /// keys: the guard neither consumes them nor posts them as section scrolling.
    @Test func theIsolationKeepsKeyboardControlsAndScopesScrolling() async throws {
        let recorder = PickerMessageRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, contentWorld: .defaultClient, name: "zigzagGuardTest")
        defer { configuration.userContentController.removeScriptMessageHandler(forName: "zigzagGuardTest", contentWorld: .defaultClient) }
        let page = try await loadedPage(Self.keyboardPage, configuration: configuration)
        let focusedOutsideBefore = try await page.evaluateJavaScript("""
        (() => { const field = document.getElementById('outside-field'); field.focus(); return document.activeElement === field; })()
        """) as? Bool
        #expect(focusedOutsideBefore == true)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#section", handler: "zigzagGuardTest"))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        let outsideBlurred = try await page.evaluateJavaScript("document.activeElement !== document.getElementById('outside-field')") as? Bool
        #expect(outsideBlurred == true)
        // No inner scroller: the arrow is prevented on the page and asked of the Mini to scroll the crop.
        let crop = try await page.evaluateJavaScript("""
        (() => {
          const event = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
          window.dispatchEvent(event);
          return event.defaultPrevented;
        })()
        """) as? Bool
        #expect(crop == true)
        for _ in 0..<100 where recorder.messages.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let key = try #require(recorder.messages.first?["sectionKey"] as? [Any])
        #expect(key.first as? String == "ArrowDown")
        #expect((key.last as? NSNumber)?.boolValue == false)
        let count = recorder.messages.count
        // With a scrollable target, the arrow scrolls it directly and posts nothing to the Mini.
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
          // section, never the page; the focused field above must have been released first.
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
        try await Task.sleep(for: .milliseconds(120))
        #expect(recorder.messages.count == count)
    }

    /// Crop scroll clamps in both directions and in the room's CSS pixels at any magnification: a zoomed room sees
    /// less of the element, so its scrollable overflow grows.
    @Test func theCropScrollClampsInBothDirectionsAtAnyScale() {
        let size = CGSize(width: 800, height: 600)
        let room = CGSize(width: 500, height: 400)
        #expect(MiniSection.clampedScroll(CGPoint(x: -10, y: 50), for: size, in: room, scale: 1) == CGPoint(x: 0, y: 50))
        #expect(MiniSection.scrollableSize(for: size, in: room, scale: 1) == CGSize(width: 300, height: 200))
        #expect(MiniSection.clampedScroll(CGPoint(x: 500, y: 999), for: size, in: room, scale: 1) == CGPoint(x: 300, y: 200))
        #expect(MiniSection.scrollableSize(for: size, in: room, scale: 2) == CGSize(width: 550, height: 400))
        #expect(MiniSection.clampedScroll(CGPoint(x: 999, y: 999), for: size, in: room, scale: 2) == CGPoint(x: 550, y: 400))
    }

    /// Touch moves obey the same ownership as wheel and keyboard: without an inner scroller they scroll the crop
    /// and never the page; over one that can consume the move they are left to WebKit natively.
    @Test func touchMovesRouteBetweenTheSectionAndItsOwnScrollers() async throws {
        let recorder = PickerMessageRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, contentWorld: .defaultClient, name: "zigzagTouchTest")
        defer { configuration.userContentController.removeScriptMessageHandler(forName: "zigzagTouchTest", contentWorld: .defaultClient) }
        let page = try await loadedPage("""
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; }
        #section { width: 300px; height: 200px; background: #eee; }
        #content { width: 600px; height: 600px; background: #cfe; }
        </style></head><body><div id="section"><div id="content"></div></div><footer style="height: 800px"></footer></body></html>
        """, configuration: configuration)
        _ = try await page.runOwnScript(MiniSection.isolateScript(for: "#section", handler: "zigzagTouchTest"))
        defer { _ = page.runOwnScript(MiniSection.stopGuardScript) }
        let crop = try await page.runOwnScript("""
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
          touch(section, 'touchstart', 10, 30);
          const move = touch(section, 'touchmove', 10, 10);
          return move.defaultPrevented;
        })()
        """) as? Bool
        #expect(crop == true)
        for _ in 0..<100 where recorder.messages.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let scroll = try #require(recorder.messages.first?["scroll"] as? [NSNumber])
        #expect(scroll.count == 2)
        #expect(scroll[0].doubleValue == 0 && scroll[1].doubleValue == 20)
        let count = recorder.messages.count
        // The section can now scroll itself: WebKit keeps the native touch scroll, and the crop is not asked to move.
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
        try await Task.sleep(for: .milliseconds(120))
        #expect(recorder.messages.count == count)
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
        let viewport = try await page.evaluateJavaScript("""
        [document.documentElement.clientWidth, document.documentElement.clientHeight]
        """) as? [Double] ?? []
        #expect(viewport.count == 2)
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
