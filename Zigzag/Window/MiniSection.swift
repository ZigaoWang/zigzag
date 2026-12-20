import AppKit
import CoreGraphics
import Foundation
import WebKit

/// A part of a page kept in Zigzag Mini, as Firefox's Mini Window does (#784).
///
/// The Mini shows the same page it always shows, scaled by **magnification** rather than `pageZoom`: zooming with
/// `pageZoom` lays a responsive page out again at a narrower width, so the columns stack and the place we meant to show
/// moves. Magnification scales what is drawn and leaves the layout alone, as a pinch does.
///
/// The part itself is an element, followed by a selector: Mini lays its own copy of the page out at a fixed layout
/// box captured from the source page, isolates the picked element in place and clips the card to its measured box.
/// Resizing or zooming only scales the fixed box; the page is never laid out again. Scroll offsets are CSS pixels of
/// the element itself, unaffected by magnification.
struct MiniSection: Equatable {
    /// How to find the element in the page.
    var selector: String
    /// Its size when it was picked, in CSS pixels: the window opens to it, and a page that hasn't answered yet is
    /// scaled from it.
    var size: CGSize
    /// The source page's layout viewport when the element was picked, in CSS pixels. The Mini lays its own copy of
    /// the page out at this size so responsive content keeps the shape it had where it was picked.
    var viewport: CGSize?

    /// The fixed CSS layout box the Mini's copy of the page is always laid out at, whatever the window's size.
    var layoutViewport: CGSize { Self.layoutViewport(for: size, viewport: viewport) }

    static func layoutViewport(for size: CGSize, viewport: CGSize?) -> CGSize {
        viewport ?? CGSize(width: max(size.width, 1024), height: max(size.height, 768))
    }

    /// The range ⌘+ and ⌘− step through, so a section and the zoom buttons agree on what's reasonable.
    static let magnificationRange: ClosedRange<Double> = 0.5...3

    /// The magnification that fits an element in a window: the smaller of the two directions, so all of the element
    /// shows and only the page around it is cut off. Not clamped to the zoom buttons' range: fitting is not a zoom
    /// step, and a fit outside it would crop or letterbox a fixed box.
    static func magnification(for size: CGSize, in window: CGSize) -> Double {
        guard size.width > 0, size.height > 0, window.width > 0, window.height > 0 else { return 1 }
        return Double(min(window.width / size.width, window.height / size.height))
    }

    /// The smallest width a section window keeps when it can be resized freely. A section's box can be narrowed
    /// below the element's own size (the element then scales down with the drag), but never below the ordinary Mini's
    /// minimum readable width. Height is free to vary down to a small room floor.
    static let minimumRoomWidth = Tokens.Metric.miniWindowMinSize.width
    static let minimumRoomHeight: CGFloat = 80
    static let maximumRoomSize = CGSize(width: 900, height: 720)

    /// How a section opens: the window's size and the magnification its element starts at. The window opens at the
    /// element's natural size (1:1), growing a very narrow element only to the minimum readable width, and capped to
    /// the usable room on screen. A capped element is not shrunk to fit: the Mini becomes a scroller instead.
    struct Opening: Equatable {
        var size: CGSize
        var scale: CGFloat
    }

    /// The room height an element keeps usable: normally the minimum room floor, never more than the element's own
    /// height (so a very short element is not padded with blank space).
    static func minimumRoomHeight(for size: CGSize) -> CGFloat {
        min(minimumRoomHeight, max(1, size.height))
    }

    /// The largest room an element of this size may ask for on a screen, with the strip counted when it is in the
    /// window: the fixed desktop cap, narrowed to the screen, leaving a tiny screen room for the window.
    static func maximumRoom(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGSize {
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let screenWidth = screen.map { max(1, $0.width) } ?? .greatestFiniteMagnitude
        let screenHeight = screen.map { max(1, $0.height - strip) } ?? .greatestFiniteMagnitude
        return CGSize(width: max(1, min(maximumRoomSize.width, screenWidth)),
                      height: max(1, min(maximumRoomSize.height, screenHeight)))
    }

    /// The scale an element opens at: natural size (1:1), stretched only when that leaves it narrower than the
    /// minimum readable width or shorter than the minimum room floor and stretching still fits the screen.
    static func openingScale(for size: CGSize, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let room = maximumRoom(for: size, on: screen, overlaysChrome: overlaysChrome)
        var scale = max(1, min(minimumRoomWidth, room.width) / size.width)
        let floor = minimumRoomHeight(for: size)
        if size.height * scale < floor {
            let byHeight = floor / size.height
            if size.width * byHeight <= room.width + 0.5 { scale = byHeight }
        }
        return scale
    }

    static func opening(for size: CGSize, layout: CGSize? = nil, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> Opening {
        guard size.width > 0, size.height > 0 else {
            return Opening(size: Tokens.Metric.miniWindowMinSize, scale: 1)
        }
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let room = maximumRoom(for: size, on: screen, overlaysChrome: overlaysChrome)
        let scale = openingScale(for: size, on: screen, overlaysChrome: overlaysChrome)
        let display = CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
        let roomWidth = max(1, min(display.width, room.width))
        let roomHeight = max(1, min(display.height, room.height))
        return Opening(size: CGSize(width: roomWidth.rounded(), height: (roomHeight + strip).rounded()), scale: scale)
    }

    /// The window to open for an element this size.
    static func windowSize(for size: CGSize, layout: CGSize? = nil, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGSize {
        opening(for: size, layout: layout, on: screen, overlaysChrome: overlaysChrome).size
    }

    /// The smallest window a section may be resized to: the minimum readable width, and enough height for the room
    /// floor (or the element's own height if it is shorter). It is never larger than the opening frame.
    static func minimumWindowSize(for size: CGSize, layout: CGSize? = nil, on screen: CGSize? = nil, overlaysChrome: Bool = false) -> CGSize {
        guard size.width > 0, size.height > 0 else { return Tokens.Metric.miniWindowMinSize }
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let room = maximumRoom(for: size, on: screen, overlaysChrome: overlaysChrome)
        let opening = opening(for: size, layout: layout, on: screen, overlaysChrome: overlaysChrome)
        let width = min(opening.size.width, max(1, min(minimumRoomWidth, room.width))).rounded()
        // Height is free to vary: the window keeps only a one-point room above the strip as its hard floor. The
        // opening and bottom-edge drags use the small usable room floor instead, while a very short element still
        // keeps its own height and can be scaled below it.
        return CGSize(width: max(1, width), height: max(1, (1 + strip).rounded()))
    }

    /// The physical scale of the fixed-layout page holder and web view needed to paint the whole element at `scale`
    /// inside `room` without letting the CSS layout viewport change. `webView.frame` is this times the layout
    /// viewport and `webView.pageZoom` is this factor, so the CSS layout size (`frame / pageZoom`) stays fixed while
    /// the larger rendered frame gives the crop room to scroll through the element and fill the window.
    static func frameScale(layout: CGSize, element: CGRect, scale: CGFloat, room: CGSize) -> CGFloat {
        guard layout.width > 0, layout.height > 0, scale > 0 else { return 1 }
        // The holder paints from the layout origin, so the frame must cover everything the clip can show of the
        // element: its measured origin plus its size at the current scale, and at least the room itself. At the
        // scroll limits the visible region reaches the element's far edge; for a region, `maxX`/`maxY` already
        // include its origin, which can be past the layout viewport when scrolling clamps at the page's edges.
        let maxX = max(element.maxX * scale, element.minX * scale + max(0, room.width))
        let maxY = max(element.maxY * scale, element.minY * scale + max(0, room.height))
        return max(1, maxX / layout.width, maxY / layout.height)
    }

    /// The same painted-frame scale before the element's place has been measured: the target starts at the layout
    /// origin, with only its size known.
    static func frameScale(layout: CGSize, element: CGSize, scale: CGFloat, room: CGSize) -> CGFloat {
        frameScale(layout: layout, element: CGRect(origin: .zero, size: element), scale: scale, room: room)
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

    /// The area of an element shown in a room of a given size at a scale, and how far it can be scrolled inside
    /// the element. Scroll offsets are in the element's own CSS pixels, relative to its top left.
    static func scrollableSize(for size: CGSize, in room: CGSize, scale: CGFloat) -> CGSize {
        guard scale > 0 else { return .zero }
        return CGSize(width: max(0, size.width - room.width / scale),
                      height: max(0, size.height - room.height / scale))
    }

    /// How far a point can scroll a section, clamped to the element's bounds at the current room.
    static func clampedScroll(_ scroll: CGPoint, for size: CGSize, in room: CGSize, scale: CGFloat) -> CGPoint {
        let limit = scrollableSize(for: size, in: room, scale: scale)
        return CGPoint(x: min(max(scroll.x, 0), limit.width), y: min(max(scroll.y, 0), limit.height))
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
    static func isolateScript(for selector: String, handler: String? = nil) -> String {
        """
        (function () {
          var previous = globalThis.__zigzagSectionGuard;
          if (previous && previous.stop) { previous.stop(); }
          var selector = \(PageFilters.jsString(selector));
          var attr = 'data-zzs-' + Math.random().toString(36).slice(2, 10);
          var styleId = 'zigzag-section-isolation';
          var handlerName = \(handler.map(PageFilters.jsString) ?? "null");
          var target = null, style = null, mutation = null, started = false, stopped = false, applying = false;
          var touchLast = null;
          var mediaMuted = typeof WeakMap === 'function' ? new WeakMap() : null;
          var watchedMedia = [];
          var post = function (body) {
            if (!handlerName) { return; }
            try { window.webkit.messageHandlers[handlerName].postMessage(body); } catch (e) {}
          };
          var postScroll = function (dx, dy) { post({ scroll: [dx, dy] }); };
          var postKey = function (key, shift) { post({ sectionKey: [key, !!shift] }); };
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
          var within = function (node) {
            return !!(target && node && node.nodeType === 1 && (node === target || target.contains(node)));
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
              node = node.parentElement;
            }
            return null;
          };
          var css = function () {
            return [
              'html, body { visibility: hidden !important; background: transparent !important; background-color: transparent !important; background-image: none !important; }',
              'html, body { overscroll-behavior: none !important; scrollbar-width: none !important; }',
              'html::-webkit-scrollbar, body::-webkit-scrollbar { display: none !important; }',
              'html body *:not([' + attr + '], [' + attr + '] *) { visibility: hidden !important; pointer-events: none !important; }',
              'html body [' + attr + '] { visibility: visible !important; pointer-events: auto !important; }',
              'html body [' + attr + '], html body [' + attr + '] * { overscroll-behavior: contain !important; }'
            ].join('\\n');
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
            } else if (style && style.parentNode) {
              style.parentNode.removeChild(style);
              style = null;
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
            var scroller = nearestScroller(event.target, dx, dy);
            if (scroller && canConsume(scroller, dx, dy)) { return; }
            event.preventDefault();
            postScroll(dx, dy);
          };
          var onTouchStart = function (event) {
            if (stopped) { return; }
            var t = event.touches && event.touches.length === 1 ? event.touches[0] : null;
            touchLast = t ? { target: event.target, x: t.clientX, y: t.clientY } : null;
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
            postScroll(dx, dy);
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
            if (canScroll(target)) { return target; }
            var all = target.querySelectorAll('*');
            for (var i = 0; i < all.length; i++) {
              if (canScroll(all[i])) { return all[i]; }
            }
            return null;
          };
          var onKeyDown = function (event) {
            if (stopped) { return; }
            if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.altKey) { return; }
            var intent = keyAxis(event);
            if (!intent) { return; }
            var active = document.activeElement;
            if (!within(active)) { active = null; }
            if (editable(active)) { return; }
            // Media and sliders own their arrow keys and space bar; let the page or player handle them first.
            if (active) {
              var activeName = (active.localName || '').toLowerCase();
              if (activeName === 'video' || activeName === 'audio' || activeName === 'iframe') { return; }
              if (active.closest && active.closest('video, audio, iframe, [role="slider"], [role="application"], [contenteditable="true"]')) { return; }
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
                node = node.parentElement;
              }
            }
            if (!scroller) { scroller = keyScroller(axis); }
            if (!scroller) {
              // No inner scroller: the section's own crop scrolls, not the page.
              event.preventDefault();
              postKey(event.key, event.shiftKey);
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
              var needApply = !target || !target.isConnected || document.querySelector(selector) !== target
                || !target.hasAttribute(attr) || !style || !style.parentNode;
              if (needApply) { apply(); return; }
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
              }
            });
            mutation.observe(document.documentElement, { subtree: true, childList: true, attributes: true });
            apply();
          };
          window.addEventListener('wheel', onWheel, { capture: true, passive: false });
          window.addEventListener('touchstart', onTouchStart, { capture: true, passive: true });
          window.addEventListener('touchmove', onTouchMove, { capture: true, passive: false });
          window.addEventListener('touchend', onTouchEnd, { capture: true, passive: true });
          window.addEventListener('touchcancel', onTouchEnd, { capture: true, passive: true });
          // Bubble phase: a page's own handlers (video players, editors) get their keys first and can claim them.
          window.addEventListener('keydown', onKeyDown, { passive: false });
          document.addEventListener('play', onPlay, true);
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
              if (mutation) { mutation.disconnect(); mutation = null; }
              if (style && style.parentNode) { style.parentNode.removeChild(style); style = null; }
              var marked = document.querySelectorAll('[' + attr + ']');
              for (var i = 0; i < marked.length; i++) { marked[i].removeAttribute(attr); }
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
        return MiniSection(selector: selector, size: CGSize(width: width, height: height), viewport: viewport)
    }

    private static func decode(_ answer: Any?) -> [String: Any]? {
        guard let text = answer as? String, let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// A strict crop of an element: its measured box in the page's viewport after scrolling (CSS pixels, top-left
/// origin), the magnification it is shown at, and how far into the element its viewport is scrolled (CSS pixels from
/// the element's top left). `PageCardView` clips to this box and offsets the fixed-layout page holder so the visible
/// part of the element fills the clip instead of the rest of the page showing around it.
struct MiniSectionCrop: Equatable {
    var element: CGRect
    var scale: CGFloat
    var scroll: CGPoint
    /// The physical scale of the fixed-layout page holder (`webView.frame` is this times the layout viewport and
    /// `pageZoom` is this): at least 1, and large enough to paint the element, fill the room and allow scrolling
    /// through the whole element while the CSS layout viewport stays fixed.
    var layoutScale: CGFloat

    init(element: CGRect, scale: CGFloat, scroll: CGPoint = .zero, layoutScale: CGFloat = 1) {
        self.element = element
        self.scale = scale
        self.scroll = scroll
        self.layoutScale = layoutScale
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

    private init(tab: Tab, webView: BrowserWebView, browser: BrowserWindowController) {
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
            if change == .url || change == .navigation || change == .webView { picker?.stop() }
        }
        Toast.show(hint, symbol: "scope", duration: 4, in: browser)
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let webView, event.window === webView.window else { return event }
        if event.type == .keyDown {
            if event.keyCode == 53 { stop(); return nil }
            if !event.modifierFlags.intersection([.command, .control]).isEmpty { stop() }
            return event
        }
        let point = webView.convert(event.locationInWindow, from: nil)
        let inside = webView.bounds.contains(point)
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
