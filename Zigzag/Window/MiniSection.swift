import AppKit
import CoreGraphics
import Foundation
import WebKit

/// A part of a page kept in Zigzag Mini, as Firefox's Mini Window does (#784).
///
/// The Mini lays its own copy of the page out at a fixed CSS layout box captured from the source page (expanded in
/// width when the picked element is wider than that viewport), isolates the element in place and clips the card to
/// its box. The card keeps the element's aspect ratio and the element always fills its room: resizing or zooming is
/// a uniform linear zoom of the fixed page, so responsive content is never laid out again. The page is drawn at a
/// capped render scale with `pageZoom` and magnification compensating, so zooming never grows the web view's frame or
/// backing store to the whole layout times the presentation scale.
struct MiniSection: Equatable {
    /// How to find the element in the page.
    var selector: String
    /// Its size when it was picked (or last measured), in CSS pixels: the window opens to it, and a page that hasn't
    /// answered yet is scaled from it.
    var size: CGSize
    /// The source page's layout viewport when the element was picked, including any scrollbar gutter, in CSS pixels.
    /// The Mini lays its own copy of the page out at this size so responsive content keeps the shape it had where it
    /// was picked.
    var viewport: CGSize?
    /// The source page's scrollbar gutters when it was picked, in layout CSS pixels. When present, isolation reserves
    /// the same gutter without showing the bar so hiding it does not widen the layout and reflow the page; when nil,
    /// there is no gutter to reserve and the document scrollbars are hidden without taking space.
    var gutters: CGSize? = nil

    /// The fixed CSS layout box the Mini's copy of the page is always laid out at, whatever the window's size. It is
    /// the captured source viewport, expanded only in width when the picked element is wider, so responsive content
    /// keeps the source height even for a tall element or a `vh` block. Expanding width is avoided for ordinary
    /// elements narrower than the source viewport, keeping the responsive layout intact.
    var layoutViewport: CGSize { Self.layoutViewport(for: size, viewport: viewport) }

    static func layoutViewport(for size: CGSize, viewport: CGSize?) -> CGSize {
        guard let viewport else {
            return CGSize(width: max(size.width, 1024), height: 768)
        }
        return CGSize(width: max(viewport.width, size.width), height: viewport.height)
    }

    /// The range ⌘+ and ⌘− step through, so a section and the zoom buttons agree on what's reasonable.
    static let magnificationRange: ClosedRange<Double> = 0.5...3

    /// The uniform scale that fits an element in a room: the smaller of the two directions, so all of the element
    /// shows and only the page around it is cut off. Not clamped to the zoom buttons' range: fitting is not a zoom
    /// step, and a fit outside it would crop or letterbox the card.
    static func magnification(for size: CGSize, in room: CGSize) -> Double {
        guard size.width > 0, size.height > 0, room.width > 0, room.height > 0 else { return 1 }
        return Double(min(room.width / size.width, room.height / size.height))
    }

    /// The narrowest readable room a section window keeps. A section may zoom out below the element's natural size,
    /// but not so far its room is narrower than the ordinary Mini's minimum readable width.
    static let minimumRoomWidth = Tokens.Metric.miniWindowMinSize.width
    static let maximumRoomSize = CGSize(width: 900, height: 720)

    /// How a section opens: the window's size (including the strip when it is in the window) and the uniform scale
    /// its element starts at.
    struct Opening: Equatable {
        var size: CGSize
        var scale: CGFloat
    }

    /// The largest room an element may open in on a screen, with the strip counted when it is in the window: the
    /// fixed desktop cap, narrowed to the screen, leaving a tiny screen room for the window.
    static func maximumRoom(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGSize {
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let screenWidth = screen.map { max(1, $0.width) } ?? .greatestFiniteMagnitude
        let screenHeight = screen.map { max(1, $0.height - strip) } ?? .greatestFiniteMagnitude
        return CGSize(width: max(1, min(maximumRoomSize.width, screenWidth)),
                      height: max(1, min(maximumRoomSize.height, screenHeight)))
    }

    /// The uniform scale an element opens at. A big element shrinks to fit the room (even below the zoom buttons'
    /// range); a small one opens at natural size, grown only to the minimum readable width when that still fits.
    static func openingScale(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let room = maximumRoom(for: size, on: screen, overlaysChrome: overlaysChrome)
        let fit = min(room.width / size.width, room.height / size.height)
        let readable = max(1, min(minimumRoomWidth, room.width) / size.width)
        return max(0.0001, min(fit, readable))
    }

    /// The opening for an element this size: aspect-locked at `openingScale`, with the strip counted in the window.
    static func opening(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> Opening {
        guard size.width > 0, size.height > 0 else {
            return Opening(size: Tokens.Metric.miniWindowMinSize, scale: 1)
        }
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let scale = openingScale(for: size, on: screen, overlaysChrome: overlaysChrome)
        let display = CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
        return Opening(size: CGSize(width: display.width.rounded(), height: (display.height + strip).rounded()),
                       scale: scale)
    }

    /// The window to open for an element this size.
    static func windowSize(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGSize {
        opening(for: size, on: screen, overlaysChrome: overlaysChrome).size
    }

    /// The smallest uniform scale a section can zoom or be resized to: the minimum readable width, or the opening
    /// scale when the element is already narrower than that at its fit (a tall element cannot grow wider than its
    /// screen fit). Never above the opening scale.
    static func minimumScale(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let room = maximumRoom(for: size, on: screen, overlaysChrome: overlaysChrome)
        let readable = min(minimumRoomWidth, room.width) / size.width
        return max(0.0001, min(openingScale(for: size, on: screen, overlaysChrome: overlaysChrome), readable))
    }

    /// The largest uniform scale a section can zoom or be resized to: the element filling the screen's usable room
    /// (the fixed desktop room when no screen is known), but not below the opening scale when it was already fitted
    /// smaller than that.
    static func maximumScale(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let room = screen.map { CGSize(width: max(1, $0.width), height: max(1, $0.height - strip)) }
            ?? CGSize(width: maximumRoomSize.width, height: maximumRoomSize.height)
        let fit = min(room.width / size.width, room.height / size.height)
        return max(minimumScale(for: size, on: screen, overlaysChrome: overlaysChrome), fit)
    }

    /// The smallest window a section may be resized or zoomed to, keeping the element's aspect ratio. It is never
    /// larger than the opening frame.
    static func minimumWindowSize(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGSize {
        guard size.width > 0, size.height > 0 else { return Tokens.Metric.miniWindowMinSize }
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let opening = opening(for: size, on: screen, overlaysChrome: overlaysChrome)
        let scale = max(0.0001, minimumScale(for: size, on: screen, overlaysChrome: overlaysChrome))
        let width = min(opening.size.width, max(1, (size.width * scale).rounded()))
        let height = min(opening.size.height, max(1, (size.height * scale + strip).rounded()))
        return CGSize(width: width, height: height)
    }

    /// The scale WebKit draws the fixed layout box at, adjusted from the presentation scale so the capped web view
    /// frame only needs to cover the element's rendered box within the layout's aspect ratio. It is the `pageZoom`,
    /// snapped so the frame is a whole number of points wide and the CSS layout width stays exact; magnification
    /// multiplies it back to the presentation scale.
    static func renderScale(for element: CGSize, layout: CGSize, presentationScale scale: CGFloat) -> CGFloat {
        let presentation = max(scale, 0.0001)
        guard layout.width > 0, layout.height > 0, element.width > 0, element.height > 0 else {
            return wholePointScale(layout: layout, renderScale: presentation)
        }
        let needed = max(element.width / layout.width, element.height / layout.height)
        return wholePointScale(layout: layout, renderScale: max(0.0001, presentation * needed))
    }

    /// A render scale raised to the nearest one whose frame is whole points wide. WebKit floors a fractional frame,
    /// which would lay the page out a few CSS pixels narrower.
    static func wholePointScale(layout: CGSize, renderScale: CGFloat) -> CGFloat {
        let width = max(layout.width, 1)
        return wholePoints(width * max(renderScale, 0.0001)) / width
    }

    /// The web view frame and holder size for laying out `layout` at a render scale, in whole points.
    static func renderedFrameSize(layout: CGSize, renderScale: CGFloat) -> CGSize {
        let layout = CGSize(width: max(layout.width, 1), height: max(layout.height, 1))
        let render = max(renderScale, 0.0001)
        return CGSize(width: wholePoints(layout.width * render), height: wholePoints(layout.height * render))
    }

    /// Rounds up to whole points, ignoring floating-point noise just above a whole number.
    private static func wholePoints(_ value: CGFloat) -> CGFloat {
        max(1, (value - 0.0001).rounded(.up))
    }

    /// The zoom-button step for a section from any scale: standard steps inside the buttons' range, and a
    /// proportional step when the fit starts below or above it, never toward it.
    static func zoomStep(from scale: CGFloat, by direction: Int) -> CGFloat {
        guard direction != 0 else { return scale }
        guard let low = ZoomLevels.steps.first, let high = ZoomLevels.steps.last else { return scale }
        let ratio: CGFloat = 1.2
        if scale < low - 0.001 || scale > high + 0.001 {
            return max(0.0001, direction > 0 ? scale * ratio : scale / ratio)
        }
        return ZoomLevels.step(scale, by: direction)
    }

    /// Where the element is now, in CSS pixels from the page's top left, or null when the page no longer has it. The
    /// answer is what the Mini scrolls to and scales from; asking again after a resize is how the section follows the
    /// element as the page lays out again.
    static func layoutScript(for selector: String) -> String {
        """
        (function () {
          var el = document.querySelector(\(PageFilters.jsString(selector)));
          if (!el) { return null; }
          var r = el.getBoundingClientRect();
          if (r.width < 1 || r.height < 1) { return null; }
          return JSON.stringify({ x: r.left + window.scrollX, y: r.top + window.scrollY,
                                  width: r.width, height: r.height });
        })()
        """
    }

    /// An element's place from an answer, or nil when the page didn't have it.
    static func place(_ answer: Any?) -> CGRect? {
        guard let object = decode(answer), let x = object["x"] as? Double, let y = object["y"] as? Double,
              let width = object["width"] as? Double, let height = object["height"] as? Double,
              width >= 1, height >= 1
        else { return nil }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// The element's actual box in the viewport after a scroll, in CSS pixels. Scroll clamping at the page's edges
    /// and a page moving its element while scrolling are both reflected here, so the crop still lines up exactly.
    static func viewportPlace(_ answer: Any?) -> CGRect? {
        guard let object = decode(answer), let left = object["left"] as? Double, let top = object["top"] as? Double,
              let width = object["width"] as? Double, let height = object["height"] as? Double,
              width >= 1, height >= 1
        else { return nil }
        return CGRect(x: left, y: top, width: width, height: height)
    }

    /// Watches the page in Zigzag's own script world for layout/scroll changes that move the element: DOM changes like
    /// lazy content, image/font loads, page resizes and the page scrolling itself. `name` is the handler to tell.
    /// Changes are checked at most every 150 ms, and only a moved or resized element is told.
    static func observeScript(handler name: String, selector: String) -> String {
        """
        (function () {
          var previous = globalThis.__zigzagSectionObserver;
          if (previous && previous.stop) { previous.stop(); }
          var mutation = null, resizeObserver = null, started = false, stopped = false;
          var options = { passive: true };
          var scrollOptions = { capture: true, passive: true };
          var checkTimer = 0, last = null;
          var box = function () {
            var el = document.querySelector(\(PageFilters.jsString(selector)));
            if (!el) { return "none"; }
            var r = el.getBoundingClientRect();
            return [r.left, r.top, r.width, r.height].map(Math.round).join(",");
          };
          var check = function () {
            checkTimer = 0;
            if (stopped) { return; }
            var now = box();
            if (now === last) { return; }
            last = now;
            try { window.webkit.messageHandlers[\(PageFilters.jsString(name))].postMessage("changed"); } catch (e) {}
          };
          var notify = function () {
            if (stopped || checkTimer) { return; }
            checkTimer = setTimeout(check, 150);
          };
          var onScroll = function () { notify(); };
          var handle = null;
          var start = function () {
            if (started || stopped) { return; }
            if (!document.documentElement) { return; }
            started = true;
            document.removeEventListener("DOMContentLoaded", onReady);
            window.removeEventListener("load", onReady, true);
            mutation = new MutationObserver(notify);
            mutation.observe(document.documentElement, { subtree: true, childList: true, attributes: true, characterData: true });
            window.addEventListener("scroll", onScroll, scrollOptions);
            window.addEventListener("resize", notify, options);
            window.addEventListener("load", notify, true);
            if (window.ResizeObserver) {
              resizeObserver = new ResizeObserver(notify);
              resizeObserver.observe(document.documentElement);
            }
            if (document.fonts && document.fonts.ready) { document.fonts.ready.then(notify); }
            notify();
          };
          var onReady = function () { start(); };
          var stop = function () {
            stopped = true;
            document.removeEventListener("DOMContentLoaded", onReady);
            window.removeEventListener("load", onReady, true);
            if (mutation) { mutation.disconnect(); mutation = null; }
            window.removeEventListener("scroll", onScroll, scrollOptions);
            window.removeEventListener("resize", notify, options);
            window.removeEventListener("load", notify, true);
            if (resizeObserver) { resizeObserver.disconnect(); resizeObserver = null; }
            if (checkTimer) { clearTimeout(checkTimer); checkTimer = 0; }
            if (globalThis.__zigzagSectionObserver === handle) { globalThis.__zigzagSectionObserver = null; }
          };
          handle = { stop: stop };
          globalThis.__zigzagSectionObserver = handle;
          if (document.documentElement && document.readyState !== "loading") {
            start();
          } else {
            document.addEventListener("DOMContentLoaded", onReady);
            window.addEventListener("load", onReady, true);
          }
        })(); 0
        """
    }

    static let stopObservingScript = "if (globalThis.__zigzagSectionObserver) { globalThis.__zigzagSectionObserver.stop(); } 0"

    /// Isolates the picked element in its own page: everything else keeps its layout and scripts but is hidden and
    /// non-interactive, the page's own ground is neutralized, and the document cannot be scrolled by the user. The
    /// target and its descendants stay live. Installs `globalThis.__zigzagSectionGuard` with `stop`, `apply` and
    /// `target`. Reapplied if the page replaces the element.
    static func isolateScript(for selector: String, gutters: CGSize? = nil) -> String {
        """
        (function () {
          var previous = globalThis.__zigzagSectionGuard;
          var key = \(PageFilters.jsString(selector + "|" + (gutters.map { "\($0.width),\($0.height)" } ?? "")));
          // Already isolated: taking the style out and putting it back would flash the rest of the page.
          if (previous && previous.key === key && previous.apply) { previous.apply(); return 0; }
          if (previous && previous.stop) { previous.stop(); }
          var selector = \(PageFilters.jsString(selector));
          var attr = 'data-zzs-' + Math.random().toString(36).slice(2, 10);
          var groundAttr = attr + '-ground';
          var styleId = 'zigzag-section-isolation';
          var groundStyle = null, themeWatch = null, soonTimer = 0, lateTimer = 0;
          var scheme = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
          var capturedGutters = \(gutters.map { "[\($0.width), \($0.height)]" } ?? "null");
          var target = null, style = null, mutation = null, started = false, stopped = false, applying = false;
          var gutterX = capturedGutters ? Math.max(0, Math.round(capturedGutters[0])) : 0;
          var gutterY = capturedGutters ? Math.max(0, Math.round(capturedGutters[1])) : 0;
          var scrollerCache = { y: undefined, x: undefined };
          var clearScrollerCache = function () { scrollerCache.y = undefined; scrollerCache.x = undefined; };
          var touchLast = null;
          var mediaMuted = typeof WeakMap === 'function' ? new WeakMap() : null;
          var watchedMedia = [];
          var canScrollOverflow = function (value) {
            return value === 'auto' || value === 'scroll' || value === 'overlay';
          };
          var canScrollY = function (el) {
            var cs = getComputedStyle(el);
            return canScrollOverflow(cs.overflowY) && el.scrollHeight > el.clientHeight + 1;
          };
          var canScrollX = function (el) {
            var cs = getComputedStyle(el);
            return canScrollOverflow(cs.overflowX) && el.scrollWidth > el.clientWidth + 1;
          };
          // One step out, as the page is laid out: through the slot an element is shown in, and out of a web component.
          var outward = function (node) {
            if (node.assignedSlot) { return node.assignedSlot; }
            if (node.parentElement) { return node.parentElement; }
            var root = node.getRootNode ? node.getRootNode() : null;
            return root && root.host || null;
          };
          var within = function (node) {
            if (!target || !node || node.nodeType !== 1) { return false; }
            for (var at = node; at; at = outward(at)) { if (at === target) { return true; } }
            return false;
          };
          // The element an event began on, and the one with the keyboard, inside a web component too.
          var source = function (event) {
            var path = event.composedPath ? event.composedPath() : [];
            return path[0] || event.target;
          };
          var focusedElement = function () {
            var el = document.activeElement;
            while (el && el.shadowRoot && el.shadowRoot.activeElement) { el = el.shadowRoot.activeElement; }
            return el;
          };
          var isInside = function (el, selector) {
            for (var at = el; at; ) {
              if (at.closest && at.closest(selector)) { return true; }
              var root = at.getRootNode ? at.getRootNode() : null;
              at = root && root.host || null;
            }
            return false;
          };
          var mediaWithin = function (el) {
            if (!target || !el) { return false; }
            var node = el;
            while (node) {
              if (node === target) { return true; }
              node = node.parentNode || node.host || null;
            }
            return false;
          };
          var mediaIn = function (root, found) {
            if (!root || !root.querySelectorAll) { return; }
            var all = root.querySelectorAll('video, audio');
            for (var i = 0; i < all.length; i++) { found.push(all[i]); }
            var hosts = root.querySelectorAll('*');
            for (var j = 0; j < hosts.length; j++) {
              if (hosts[j].shadowRoot) { mediaIn(hosts[j].shadowRoot, found); }
            }
          };
          var guardMedia = function (el) {
            if (!el || !el.tagName || !/^(VIDEO|AUDIO)$/.test(el.tagName)) { return; }
            if (mediaWithin(el)) {
              if (mediaMuted && mediaMuted.has(el)) {
                try { el.muted = mediaMuted.get(el); } catch (e) {}
                mediaMuted.delete(el);
              }
              return;
            }
            if (mediaMuted && !mediaMuted.has(el)) {
              mediaMuted.set(el, !!el.muted);
            }
            try {
              if (!el.paused) { el.pause(); }
              if (!el.muted) { el.muted = true; }
            } catch (e) {}
            watchMedia(el);
          };
          var silenceOutside = function () {
            var found = [];
            mediaIn(document, found);
            for (var i = 0; i < found.length; i++) { guardMedia(found[i]); }
          };
          var onPlay = function (event) {
            if (stopped) { return; }
            var el = event.target;
            if (!el || !el.tagName || !/^(VIDEO|AUDIO)$/.test(el.tagName)) {
              var path = event.composedPath ? event.composedPath() : [];
              el = null;
              for (var i = 0; i < path.length; i++) {
                if (path[i] && path[i].tagName && /^(VIDEO|AUDIO)$/.test(path[i].tagName)) { el = path[i]; break; }
              }
            }
            if (!el || (target && mediaWithin(el))) { return; }
            guardMedia(el);
            try { el.pause(); } catch (e) {}
          };
          var onVolume = function (event) {
            if (stopped) { return; }
            var el = event.currentTarget || event.target;
            if (!el || (target && mediaWithin(el))) { return; }
            guardMedia(el);
          };
          var watchMedia = function (el) {
            if (!el || !onPlay || watchedMedia.indexOf(el) >= 0) { return; }
            watchedMedia.push(el);
            el.addEventListener('play', onPlay);
            el.addEventListener('playing', onPlay);
            el.addEventListener('volumechange', onVolume);
          };
          var canConsume = function (el, dx, dy) {
            if (!el) { return false; }
            var vertical = Math.abs(dy) >= Math.abs(dx);
            if (vertical && Math.abs(dy) > 0 && canScrollY(el)) {
              var maxY = el.scrollHeight - el.clientHeight;
              return dy > 0 ? el.scrollTop < maxY - 0.5 : el.scrollTop > 0.5;
            }
            if (!vertical && Math.abs(dx) > 0 && canScrollX(el)) {
              var maxX = el.scrollWidth - el.clientWidth;
              return dx > 0 ? el.scrollLeft < maxX - 0.5 : el.scrollLeft > 0.5;
            }
            return false;
          };
          var nearestScroller = function (from, dx, dy) {
            if (!target || (!dx && !dy)) { return null; }
            var vertical = Math.abs(dy) >= Math.abs(dx);
            var node = from && from.nodeType === 1 ? from : from && from.parentElement;
            while (node && within(node)) {
              if (vertical ? canScrollY(node) : canScrollX(node)) { return node; }
              if (node === target) { break; }
              node = outward(node);
            }
            return null;
          };
          var clear = function (color) { return color === 'transparent' || /[,\\/]\\s*0(\\.0+)?\\)$/.test(color) && /^rgba|\\//.test(color); };
          var opaque = function (color) { return !/^rgba/.test(color) && color.indexOf('/') < 0 && color !== 'transparent'; };
          // What the page paints behind the target, read before the isolation takes it away: its ancestors' colors down
          // to the first solid one. A picture on one of them is left where it is, under the target.
          var ground = function () {
            var own = getComputedStyle(target);
            if (opaque(own.backgroundColor) && parseFloat(own.borderTopLeftRadius) === 0 && parseFloat(own.borderBottomRightRadius) === 0) { return null; }
            var colors = [], walked = [], pictured = false, base = 'Canvas', picture = null;
            var node = target.parentNode || null;
            while (node) {
              if (node.nodeType !== 1) { node = node.host || null; continue; }
              var cs = getComputedStyle(node), color = cs.backgroundColor;
              var root = node === document.documentElement || node === document.body;
              var hasPicture = cs.backgroundImage !== 'none';
              if (root && hasPicture && !picture) {
                picture = { image: cs.backgroundImage, size: cs.backgroundSize, position: cs.backgroundPosition,
                            repeat: cs.backgroundRepeat, attachment: cs.backgroundAttachment };
              } else if (!root && hasPicture && !canScrollY(node) && !canScrollX(node)) {
                pictured = true;
              }
              if (!root && (hasPicture || !clear(color)) && !canScrollY(node) && !canScrollX(node)) { walked.push(node); }
              if (opaque(color)) { base = color; break; }
              if (!clear(color)) { colors.push(color); }
              node = node.parentNode;
            }
            if (pictured) {
              for (var i = 0; i < walked.length; i++) { walked[i].setAttribute(groundAttr, ''); }
              colors = [];
            }
            var images = colors.map(function (c) { return 'linear-gradient(' + c + ', ' + c + ')'; });
            var layers = function (first, last) { return colors.map(function () { return first; }).concat(picture ? [last] : []).join(', '); };
            var rule = 'visibility: visible !important; background-color: ' + base + ' !important;';
            if (picture) { images.push(picture.image); }
            if (images.length) {
              rule += ' background-image: ' + images.join(', ') + ' !important;';
              if (picture) {
                rule += ' background-size: ' + layers('auto', picture.size) + ' !important; background-position: ' + layers('0% 0%', picture.position)
                  + ' !important; background-repeat: ' + layers('repeat', picture.repeat) + ' !important; background-attachment: '
                  + layers('scroll', picture.attachment) + ' !important;';
              }
            }
            return 'html:root { ' + rule + ' }';
          };
          // The page's ground in a style of its own, read again as the page changes its colors: emptied, read and
          // filled in one go, so nothing is drawn in between and the rest of the page never shows.
          var paintGround = function () {
            if (stopped || !target || !target.isConnected) { return; }
            var grounds = document.querySelectorAll('[' + groundAttr + ']');
            for (var g = 0; g < grounds.length; g++) { grounds[g].removeAttribute(groundAttr); }
            if (!groundStyle || !groundStyle.parentNode) {
              groundStyle = document.createElement('style');
              groundStyle.id = styleId + '-ground';
              (document.head || document.documentElement).appendChild(groundStyle);
            }
            groundStyle.textContent = '';
            var behind = ground();
            groundStyle.textContent = 'html, body { background: transparent !important; background-color: transparent !important; background-image: none !important; }'
              + (behind ? '\\n' + behind : '');
          };
          // The page's theme changed: soon, and once more when its colors have settled.
          var repaintGround = function () {
            if (stopped) { return; }
            if (!soonTimer) { soonTimer = setTimeout(function () { soonTimer = 0; paintGround(); }, 60); }
            if (lateTimer) { clearTimeout(lateTimer); }
            lateTimer = setTimeout(function () { lateTimer = 0; paintGround(); }, 500);
          };
          var watchTheme = function () {
            if (stopped) { return; }
            if (themeWatch) { themeWatch.disconnect(); } else { themeWatch = new MutationObserver(repaintGround); }
            themeWatch.observe(document.documentElement, { attributes: true });
            if (document.body) { themeWatch.observe(document.body, { attributes: true }); }
          };
          var onLoaded = function () { watchTheme(); repaintGround(); };
          var css = function () {
            // No fade on the page's own ground: it would be read halfway.
            var lines = ['html, body { visibility: hidden !important; transition: none !important; }'];
            if (gutterX > 0 || gutterY > 0) {
              // Keep the picker-captured scrollbar gutter without showing or using its bar, so hiding the scrollbar
              // does not give the layout wider content and reflow it. The widths are source layout CSS pixels, not
              // re-measured here after a Mini render scale or magnification has been applied.
              var overflow = '';
              if (gutterX > 0) { overflow += ' overflow-y: scroll !important;'; }
              if (gutterY > 0) { overflow += ' overflow-x: scroll !important;'; }
              lines.push('html { overscroll-behavior: none !important;' + overflow + ' }');
              lines.push('body { overscroll-behavior: none !important; }');
              lines.push('html::-webkit-scrollbar { width: ' + gutterX + 'px !important; height: ' + gutterY + 'px !important; background: transparent !important; }');
              lines.push('html::-webkit-scrollbar-track, html::-webkit-scrollbar-thumb, html::-webkit-scrollbar-corner { background: transparent !important; }');
            } else {
              // No captured gutter: hide the document scrollbars without reserving any space.
              lines.push('html, body { overscroll-behavior: none !important; scrollbar-width: none !important; }');
              lines.push('html::-webkit-scrollbar, body::-webkit-scrollbar { display: none !important; }');
            }
            lines.push(
              'html body *:not([' + attr + '], [' + attr + '] *) { visibility: hidden !important; pointer-events: none !important; }',
              'html body [' + attr + '] { visibility: visible !important; pointer-events: auto !important; }',
              'html body [' + attr + '], html body [' + attr + '] * { overscroll-behavior: contain !important; }',
              'html body [' + groundAttr + '] { visibility: visible !important; }',
              'html body [' + groundAttr + ']::before, html body [' + groundAttr + ']::after { visibility: hidden !important; }'
            );
            return lines.join('\\n');
          };
          var silenceAdded = function (root) {
            if (!root || root.nodeType !== 1) { return; }
            if (root.tagName && /^(VIDEO|AUDIO)$/.test(root.tagName)) { guardMedia(root); }
            var found = [];
            mediaIn(root, found);
            for (var i = 0; i < found.length; i++) { guardMedia(found[i]); }
          };
          var apply = function () {
            if (stopped) { return; }
            var found = document.querySelector(selector);
            target = found;
            silenceOutside();
            var focused = document.activeElement;
            if (focused && focused !== document.body && focused !== document.documentElement && !within(focused)) {
              try { focused.blur(); } catch (e) {}
            }
            applying = true;
            clearScrollerCache();
            var marked = document.querySelectorAll('[' + attr + ']');
            for (var i = 0; i < marked.length; i++) {
              if (marked[i] !== target) { marked[i].removeAttribute(attr); }
            }
            if (target) {
              if (!target.hasAttribute(attr)) { target.setAttribute(attr, ''); }
              if (!style || !style.parentNode) {
                var old = document.getElementById(styleId);
                if (old && old.parentNode) { old.parentNode.removeChild(old); }
                style = document.createElement('style');
                style.id = styleId;
                style.textContent = css();
                (document.head || document.documentElement).appendChild(style);
              }
              paintGround();
            } else {
              if (style && style.parentNode) { style.parentNode.removeChild(style); }
              if (groundStyle && groundStyle.parentNode) { groundStyle.parentNode.removeChild(groundStyle); }
              style = null;
              groundStyle = null;
            }
            applying = false;
            if (mutation) { mutation.takeRecords(); }
          };
          var onWheel = function (event) {
            if (stopped) { return; }
            var dx = event.deltaX || 0, dy = event.deltaY || 0;
            if (event.deltaMode === 1) { dx *= 16; dy *= 16; }
            else if (event.deltaMode === 2) { dx *= 400; dy *= 400; }
            if (!dx && !dy) { return; }
            var scroller = nearestScroller(source(event), dx, dy);
            if (scroller && canConsume(scroller, dx, dy)) { return; }
            event.preventDefault();
          };
          var onTouchStart = function (event) {
            if (stopped) { return; }
            var t = event.touches && event.touches.length === 1 ? event.touches[0] : null;
            touchLast = t ? { target: source(event), x: t.clientX, y: t.clientY } : null;
          };
          var onTouchMove = function (event) {
            if (stopped || !touchLast) { return; }
            var t = event.touches && event.touches[0];
            if (!t) { return; }
            var dx = touchLast.x - t.clientX, dy = touchLast.y - t.clientY;
            touchLast.x = t.clientX;
            touchLast.y = t.clientY;
            if (!dx && !dy) { return; }
            var scroller = nearestScroller(touchLast.target, dx, dy);
            if (scroller && canConsume(scroller, dx, dy)) { return; }
            event.preventDefault();
          };
          var onTouchEnd = function () { touchLast = null; };
          var editable = function (el) {
            if (!el) { return false; }
            if (el.isContentEditable) { return true; }
            var name = (el.localName || '').toLowerCase();
            return name === 'input' || name === 'textarea' || name === 'select';
          };
          var keyAxis = function (event) {
            var key = event.key;
            if (key === 'ArrowDown' || key === 'PageDown' || (key === ' ' && !event.shiftKey)) { return ['y', 1]; }
            if (key === 'ArrowUp' || key === 'PageUp' || (key === ' ' && event.shiftKey)) { return ['y', -1]; }
            if (key === 'ArrowRight') { return ['x', 1]; }
            if (key === 'ArrowLeft') { return ['x', -1]; }
            if (key === 'Home') { return ['y', 'home']; }
            if (key === 'End') { return ['y', 'end']; }
            if (key === ' ' || key === 'Spacebar') { return ['y', 1]; }
            return null;
          };
          var keyScroller = function (axis) {
            if (!target) { return null; }
            var canScroll = axis === 'y' ? canScrollY : canScrollX;
            var cached = scrollerCache[axis];
            if (cached !== undefined) {
              if (cached) {
                if (cached.isConnected && within(cached) && canScroll(cached)) { return cached; }
              } else if (!canScroll(target)) {
                return null;
              }
              scrollerCache[axis] = undefined;
            }
            var found = canScroll(target) ? target : null;
            if (!found) {
              var all = target.querySelectorAll('*');
              for (var i = 0; i < all.length; i++) {
                if (canScroll(all[i])) { found = all[i]; break; }
              }
            }
            scrollerCache[axis] = found;
            return found;
          };
          var onKeyDown = function (event) {
            if (stopped) { return; }
            if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.altKey) { return; }
            var intent = keyAxis(event);
            if (!intent) { return; }
            var active = focusedElement();
            if (!within(active)) { active = null; }
            if (editable(active)) { return; }
            // Media and sliders own their arrow keys and space bar; let the page or player handle them first.
            if (active) {
              var activeName = (active.localName || '').toLowerCase();
              if (activeName === 'video' || activeName === 'audio' || activeName === 'iframe') { return; }
              if (isInside(active, 'video, audio, iframe, [role="slider"], [role="application"], [contenteditable="true"]')) { return; }
            }
            // Space activates a focused button or summary; leave that to the control.
            if ((event.key === ' ' || event.key === 'Spacebar') && active && within(active)) {
              var name = (active.localName || '').toLowerCase();
              var role = (active.getAttribute('role') || '').toLowerCase();
              if (name === 'button' || name === 'summary' || role === 'button') { return; }
            }
            var axis = intent[0], direction = intent[1];
            var scroller = null;
            if (active && within(active) && !editable(active)) {
              var node = active;
              var canScroll = axis === 'y' ? canScrollY : canScrollX;
              while (node && within(node)) {
                if (canScroll(node)) { scroller = node; break; }
                if (node === target) { break; }
                node = outward(node);
              }
            }
            if (!scroller) { scroller = keyScroller(axis); }
            if (!scroller) {
              // No inner scroller: the section has no crop scroller and the document stays locked.
              event.preventDefault();
              return;
            }
            event.preventDefault();
            if (axis === 'y') {
              var maxY = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
              var stepY = event.key === 'ArrowDown' || event.key === 'ArrowUp' ? 40 : Math.max(40, Math.round(scroller.clientHeight * 0.85));
              var top = direction === 'home' ? 0 : direction === 'end' ? maxY : Math.max(0, Math.min(maxY, scroller.scrollTop + direction * stepY));
              scroller.scrollTo({ top: top, behavior: 'instant' });
            } else {
              var maxX = Math.max(0, scroller.scrollWidth - scroller.clientWidth);
              var stepX = event.key === 'ArrowLeft' || event.key === 'ArrowRight' ? 40 : Math.max(40, Math.round(scroller.clientWidth * 0.85));
              var left = Math.max(0, Math.min(maxX, scroller.scrollLeft + direction * stepX));
              scroller.scrollTo({ left: left, behavior: 'instant' });
            }
          };
          var onReady = function () { start(); };
          var start = function () {
            if (started || stopped) { return; }
            if (!document.documentElement) { return; }
            started = true;
            document.removeEventListener('DOMContentLoaded', onReady);
            mutation = new MutationObserver(function (records) {
              if (stopped || applying) { return; }
              // Only re-query the document when the target actually needs isolation again; while it is connected
              // and marked with its style in place, unrelated page mutations stay local to their added nodes.
              if (!target || !target.isConnected || !target.hasAttribute(attr) || !style || !style.parentNode
                  || !groundStyle || !groundStyle.parentNode) {
                apply();
                return;
              }
              for (var r = 0; r < records.length; r++) {
                var record = records[r];
                if (record.type === 'childList') {
                  for (var a = 0; a < record.addedNodes.length; a++) {
                    silenceAdded(record.addedNodes[a]);
                  }
                } else if (record.type === 'attributes' && record.target === target && record.attributeName === attr) {
                  apply();
                  return;
                }
                if (record.target && (record.target === target || target.contains(record.target))) {
                  clearScrollerCache();
                }
              }
            });
            mutation.observe(document.documentElement, { subtree: true, childList: true, attributes: true,
                                                         attributeFilter: [attr] });
            apply();
            watchTheme();
          };
          window.addEventListener('wheel', onWheel, { capture: true, passive: false });
          window.addEventListener('touchstart', onTouchStart, { capture: true, passive: true });
          window.addEventListener('touchmove', onTouchMove, { capture: true, passive: false });
          window.addEventListener('touchend', onTouchEnd, { capture: true, passive: true });
          window.addEventListener('touchcancel', onTouchEnd, { capture: true, passive: true });
          // Bubble phase: a page's own handlers (video players, editors) get their keys first and can claim them.
          window.addEventListener('keydown', onKeyDown, { passive: false });
          document.addEventListener('play', onPlay, true);
          document.addEventListener('DOMContentLoaded', onLoaded);
          window.addEventListener('load', onLoaded);
          if (scheme) { scheme.addEventListener('change', repaintGround); }
          var restoreMedia = function () {
            for (var w = 0; w < watchedMedia.length; w++) {
              var watched = watchedMedia[w];
              // Restore even media removed from the document while isolated; it still holds its own mute state.
              if (mediaMuted && mediaMuted.has(watched)) {
                try { watched.muted = mediaMuted.get(watched); } catch (e) {}
                mediaMuted.delete(watched);
              }
              watched.removeEventListener('play', onPlay);
              watched.removeEventListener('playing', onPlay);
              watched.removeEventListener('volumechange', onVolume);
            }
            watchedMedia = [];
            var found = [];
            mediaIn(document, found);
            for (var i = 0; i < found.length; i++) {
              var el = found[i];
              if (mediaMuted && mediaMuted.has(el)) {
                try { el.muted = mediaMuted.get(el); } catch (e) {}
                mediaMuted.delete(el);
              }
            }
          };
          var handle = {
            key: key,
            apply: apply,
            target: function () { return target; },
            stop: function () {
              stopped = true;
              window.removeEventListener('wheel', onWheel, true);
              window.removeEventListener('touchstart', onTouchStart, true);
              window.removeEventListener('touchmove', onTouchMove, true);
              window.removeEventListener('touchend', onTouchEnd, true);
              window.removeEventListener('touchcancel', onTouchEnd, true);
              window.removeEventListener('keydown', onKeyDown);
              document.removeEventListener('play', onPlay, true);
              restoreMedia();
              document.removeEventListener('DOMContentLoaded', onReady);
              document.removeEventListener('DOMContentLoaded', onLoaded);
              window.removeEventListener('load', onLoaded);
              if (scheme) { scheme.removeEventListener('change', repaintGround); }
              if (soonTimer) { clearTimeout(soonTimer); }
              if (lateTimer) { clearTimeout(lateTimer); }
              if (themeWatch) { themeWatch.disconnect(); themeWatch = null; }
              if (mutation) { mutation.disconnect(); mutation = null; }
              if (style && style.parentNode) { style.parentNode.removeChild(style); style = null; }
              if (groundStyle && groundStyle.parentNode) { groundStyle.parentNode.removeChild(groundStyle); groundStyle = null; }
              var marked = document.querySelectorAll('[' + attr + ']');
              for (var i = 0; i < marked.length; i++) { marked[i].removeAttribute(attr); }
              var grounds = document.querySelectorAll('[' + groundAttr + ']');
              for (var g = 0; g < grounds.length; g++) { grounds[g].removeAttribute(groundAttr); }
              var old = document.getElementById(styleId);
              if (old && old.parentNode) { old.parentNode.removeChild(old); }
              target = null;
              if (globalThis.__zigzagSectionGuard === handle) { globalThis.__zigzagSectionGuard = null; }
            }
          };
          globalThis.__zigzagSectionGuard = handle;
          if (document.documentElement) {
            start();
          } else {
            document.addEventListener('DOMContentLoaded', onReady);
          }
          return 0;
        })()
        """
    }

    static let stopGuardScript = "if (globalThis.__zigzagSectionGuard) { globalThis.__zigzagSectionGuard.stop(); } 0"

    /// Places the picked element in one instant, ancestor-aware scroll and measures its viewport box in the same
    /// step. `resetScroll` puts a scrollable target's own scroll at its top-left (the first placement); later follows
    /// keep the user's inner scroll. A page's smooth scroll CSS never animates it.
    static func placeScript(for selector: String, resetScroll: Bool = false) -> String {
        """
        (function () {
          var guard = globalThis.__zigzagSectionGuard;
          if (guard && guard.apply) { guard.apply(); }
          var el = document.querySelector(\(PageFilters.jsString(selector)));
          if (!el) { return null; }
          if (\(resetScroll ? "true" : "false")) {
            try { el.scrollTop = 0; el.scrollLeft = 0; } catch (e) {}
          }
          if (el.scrollIntoView) {
            try { el.scrollIntoView({ block: 'start', inline: 'start', behavior: 'instant' }); }
            catch (e) { el.scrollIntoView(true); }
          }
          var r = el.getBoundingClientRect();
          if (r.width < 1 || r.height < 1) { return null; }
          return JSON.stringify({ left: r.left, top: r.top, width: r.width, height: r.height });
        })()
        """
    }

    /// A picked element from the picker's message: the selector it reported and its size in CSS pixels.
    static func section(in body: [String: Any]) -> MiniSection? {
        guard let selector = body["section"] as? String, !selector.isEmpty,
              let width = (body["width"] as? NSNumber)?.doubleValue,
              let height = (body["height"] as? NSNumber)?.doubleValue,
              width >= 8, height >= 8
        else { return nil }
        var viewport: CGSize?
        if let viewportWidth = (body["viewportWidth"] as? NSNumber)?.doubleValue,
           let viewportHeight = (body["viewportHeight"] as? NSNumber)?.doubleValue,
           viewportWidth >= 1, viewportHeight >= 1 {
            viewport = CGSize(width: viewportWidth, height: viewportHeight)
        }
        var gutters: CGSize?
        if let gutterWidth = (body["scrollbarWidth"] as? NSNumber)?.doubleValue,
           let gutterHeight = (body["scrollbarHeight"] as? NSNumber)?.doubleValue {
            gutters = CGSize(width: max(0, gutterWidth), height: max(0, gutterHeight))
        }
        return MiniSection(selector: selector, size: CGSize(width: width, height: height), viewport: viewport, gutters: gutters)
    }

    private static func decode(_ answer: Any?) -> [String: Any]? {
        guard let text = answer as? String, let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// The box of the picked element, the uniform presentation scale it is shown at, and the capped render scale the
/// fixed-layout page is drawn at: `PageCardView` clips to the card's whole room and offsets the fixed-layout page
/// holder so the element's measured box fills that room exactly.
struct MiniSectionCrop: Equatable {
    var element: CGRect
    var scale: CGFloat
    var renderScale: CGFloat

    init(element: CGRect, scale: CGFloat, renderScale: CGFloat) {
        self.element = element
        self.scale = scale
        self.renderScale = renderScale
    }
}

/// Picks the part of a page to keep in Zigzag Mini (#784): the same on-page overlay as Zap Element, with an inline
/// element under the pointer walked out to the nearest block around it. A click confirms the outlined element and
/// opens the Mini; Esc, a shortcut or navigation cancels. One page at a time.
final class MiniSectionPicker: NSObject, WKScriptMessageHandler {
    private(set) static var current: MiniSectionPicker?
    static let messageName = "zigzagSection"

    static let hint = String(localized: "Click the part to keep in Zigzag Mini. Press Esc to cancel.",
                             comment: "Toast while picking the part of a page to keep in Zigzag Mini, the small window for one page.")

    private weak var tab: Tab?
    private weak var webView: BrowserWebView?
    private weak var browser: BrowserWindowController?
    private var monitor: Any?
    private var tabToken: SignalToken?
    /// The page's address as picking began.
    private let pageAtStart: URL?

    private init(tab: Tab, webView: BrowserWebView, browser: BrowserWindowController) {
        pageAtStart = tab.url
        self.tab = tab
        self.webView = webView
        self.browser = browser
    }

    /// `at`: the right-clicked point in the page's CSS pixels, whose block is picked until the pointer moves.
    static func start(in webView: BrowserWebView, browser: BrowserWindowController, at point: CGPoint? = nil) {
        current?.stop()
        // One picker at a time: Zap Element's steps aside if it was running.
        ZapPicker.current?.stop()
        guard let tab = webView.owner, webView.window != nil, ZapPicker.canZap(tab) else { return }
        let picker = MiniSectionPicker(tab: tab, webView: webView, browser: browser)
        current = picker
        let content = webView.configuration.userContentController
        content.removeScriptMessageHandler(forName: messageName, contentWorld: PageBoosts.world)
        content.add(picker, contentWorld: PageBoosts.world, name: messageName)
        let accent = DarkPages.hex(Brand.Theme.for(webView).accent)
        webView.runOwnScript(PageBoosts.pickerSource(accent: accent, hint: hint, message: messageName, section: true, start: point),
                             world: PageBoosts.world)
        browser.window?.makeFirstResponder(webView)
        // Esc, shortcuts and clicks outside the page end it from Zigzag's side too. A left click inside the page is
        // swallowed natively and drives the picker directly, so a page's own click or overlay handler can never eat
        // the pick or see the click.
        picker.monitor = TouchPress.addMonitor(matching: [.keyDown, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown]) { [weak picker] event in
            guard let picker else { return event }
            return picker.handle(event)
        }
        picker.tabToken = tab.changed.observe { [weak picker] change in
            guard let picker, ZapPicker.isAnotherPage(change, in: picker.tab, from: picker.pageAtStart) else { return }
            picker.stop()
        }
        Toast.show(hint, symbol: "scope", duration: 4, owner: picker, in: browser)
    }

    /// Whether `point` (in window coordinates) is over the page itself rather than app UI floating over it. A click
    /// on app UI belongs to that UI even when its frame lies inside the web view's bounds.
    static func pointIsInPage(_ point: NSPoint, webView: WKWebView) -> Bool {
        guard let window = webView.window, let content = window.contentView else { return false }
        guard webView.bounds.contains(webView.convert(point, from: nil)) else { return false }
        let inContent = content.convert(point, from: nil)
        guard let hit = content.hitTest(inContent) else { return false }
        return hit === webView || hit.isDescendant(of: webView)
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let webView, event.window === webView.window else { return event }
        if event.type == .keyDown {
            if event.keyCode == 53 { stop(); return nil }
            if !event.modifierFlags.intersection([.command, .control]).isEmpty { stop() }
            return event
        }
        let point = webView.convert(event.locationInWindow, from: nil)
        let inside = webView.bounds.contains(point) && Self.pointIsInPage(event.locationInWindow, webView: webView)
        switch event.type {
        case .leftMouseDown:
            guard inside else { stop(); return event }
            // A page's own handlers never see the press; the picker chooses under the pointer directly.
            let zoom = max(webView.pageZoom * webView.magnification, 0.0001)
            let x = Double(point.x / zoom)
            let y = Double((webView.isFlipped ? point.y : webView.bounds.height - point.y) / zoom)
            webView.runOwnScript("window.__zigzagZap && window.__zigzagZap.pickAt(\(x), \(y)); 0", world: PageBoosts.world)
            return nil
        case .leftMouseUp, .leftMouseDragged:
            guard inside else { stop(); return event }
            return nil
        default:
            if !inside { stop() }
            return event
        }
    }

    /// Removes the picker so the page gets clicks again.
    func stop() {
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        tabToken = nil
        if let webView {
            webView.runOwnScript(PageBoosts.stopSource, world: PageBoosts.world)
            webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageName, contentWorld: PageBoosts.world)
        }
        if let browser { Toast.hide(for: self, in: browser) }
        if Self.current === self { Self.current = nil }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard Self.current === self, message.frameInfo.isMainFrame, message.webView === webView,
              let body = message.body as? [String: Any] else { return }
        if body["done"] != nil { stop(); return }
        guard let section = MiniSection.section(in: body) else {
            if body["failed"] != nil, let browser {
                Toast.show(String(localized: "That can’t be kept in Zigzag Mini. Try something around it.",
                                  comment: "Toast when the part clicked with Open Section in Zigzag Mini can't be named well enough to follow."),
                           symbol: "scope", in: browser)
            }
            return
        }
        guard let tab, let browser else { stop(); return }
        let url = tab.url
        stop()
        Self.open(section, from: url, in: browser, opener: tab)
    }

    /// Opens a picked section as a Mini window with Keep on Top.
    @discardableResult
    static func open(_ section: MiniSection, from url: URL?, in browser: BrowserWindowController,
                     opener: Tab?) -> MiniWindowController {
        MiniWindowController.open(section: section, from: url, in: browser, opener: opener)
    }
}
