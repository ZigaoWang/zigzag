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
/// The part itself is an element, followed by a selector: Mini asks where it is, scales it to fill the window, and asks
/// again whenever the window changes size. Scroll positions are the page's own CSS pixels and are unaffected by
/// magnification, so the two don't fight.
struct MiniSection: Equatable {
    /// How to find the element in the page.
    var selector: String
    /// Its size when it was picked, in CSS pixels: the window opens to it, and a page that hasn't answered yet is
    /// scaled from it.
    var size: CGSize

    /// The range ⌘+ and ⌘− step through, so a section and the zoom buttons agree on what's reasonable.
    static let magnificationRange: ClosedRange<Double> = 0.5...3

    /// The magnification that fits an element in a window: the smaller of the two directions, so all of the element
    /// shows and only the page around it is cut off.
    static func magnification(for size: CGSize, in window: CGSize) -> Double {
        guard size.width > 0, size.height > 0, window.width > 0, window.height > 0 else { return 1 }
        let fit = min(Double(window.width / size.width), Double(window.height / size.height))
        return min(max(fit, magnificationRange.lowerBound), magnificationRange.upperBound)
    }

    /// The window to open for an element this size: the page's room for it, plus the strip, within what can be read
    /// and what fits on screen.
    static func windowSize(for size: CGSize, on screen: CGSize? = nil) -> CGSize {
        let strip = Tokens.Metric.miniStripHeight
        let smallest = CGSize(width: 240, height: 180)
        let largest = CGSize(width: 900, height: 720)
        var contentWidth = min(max(size.width, smallest.width), largest.width)
        var contentHeight = min(max(size.height, smallest.height), largest.height)
        if let screen {
            contentWidth = min(contentWidth, max(smallest.width, screen.width))
            contentHeight = min(contentHeight, max(smallest.height, screen.height - strip))
        }
        let window = CGSize(width: max(Tokens.Metric.miniWindowMinSize.width, contentWidth),
                            height: max(Tokens.Metric.miniWindowMinSize.height, contentHeight + strip))
        return CGSize(width: window.width.rounded(), height: window.height.rounded())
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
                                  width: Math.round(r.width), height: Math.round(r.height) });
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

    /// Scrolls the page to an element's document place. Magnification leaves `window.scrollTo`'s CSS coordinates
    /// alone; asking where the element ended up afterwards catches clamped scrolling. The observer quiets the echo
    /// of our own scroll so following the page doesn't chase itself.
    static func scrollScript(to place: CGRect) -> String {
        """
        (function () {
          var observer = globalThis.__zigzagSectionObserver;
          if (observer && observer.beginSelfScroll) { observer.beginSelfScroll(); }
          window.scrollTo(\(place.minX), \(place.minY));
        })(); 0
        """
    }

    /// The element's actual viewport box after scrolling, in CSS pixels from the viewport's top left.
    static func measureScript(for selector: String) -> String {
        """
        (function () {
          var el = document.querySelector(\(PageFilters.jsString(selector)));
          if (!el) { return null; }
          var r = el.getBoundingClientRect();
          if (r.width < 1 || r.height < 1) { return null; }
          var observer = globalThis.__zigzagSectionObserver;
          if (observer && observer.settle) { observer.settle(); }
          return JSON.stringify({ left: r.left, top: r.top, width: r.width, height: r.height });
        })()
        """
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
          var quietScroll = false, quietTimer = 0, checkTimer = 0, last = null;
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
          var onScroll = function () {
            if (quietScroll) {
              quietScroll = false;
              if (quietTimer) { clearTimeout(quietTimer); quietTimer = 0; }
              return;
            }
            notify();
          };
          var handle = null;
          var start = function () {
            if (started || stopped) { return; }
            if (!document.documentElement) { return; }
            started = true;
            document.removeEventListener("DOMContentLoaded", onReady);
            window.removeEventListener("load", onReady, true);
            mutation = new MutationObserver(notify);
            mutation.observe(document.documentElement, { subtree: true, childList: true, attributes: true, characterData: true });
            window.addEventListener("scroll", onScroll, options);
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
            window.removeEventListener("scroll", onScroll, options);
            window.removeEventListener("resize", notify, options);
            window.removeEventListener("load", notify, true);
            if (resizeObserver) { resizeObserver.disconnect(); resizeObserver = null; }
            if (quietTimer) { clearTimeout(quietTimer); quietTimer = 0; }
            if (checkTimer) { clearTimeout(checkTimer); checkTimer = 0; }
            quietScroll = false;
            if (globalThis.__zigzagSectionObserver === handle) { globalThis.__zigzagSectionObserver = null; }
          };
          handle = {
            stop: stop,
            settle: function () { last = box(); },
            beginSelfScroll: function () {
              quietScroll = true;
              if (quietTimer) { clearTimeout(quietTimer); }
              quietTimer = setTimeout(function () { quietScroll = false; quietTimer = 0; }, 100);
            }
          };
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

    /// A picked element from the picker's message: the selector it reported and its size in CSS pixels.
    static func section(in body: [String: Any]) -> MiniSection? {
        guard let selector = body["section"] as? String, !selector.isEmpty,
              let width = (body["width"] as? NSNumber)?.doubleValue,
              let height = (body["height"] as? NSNumber)?.doubleValue,
              width >= 8, height >= 8
        else { return nil }
        return MiniSection(selector: selector, size: CGSize(width: width, height: height))
    }

    private static func decode(_ answer: Any?) -> [String: Any]? {
        guard let text = answer as? String, let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// A strict crop of an element: its measured box in the page's viewport after scrolling (CSS pixels, top-left
/// origin) and the magnification it is shown at. `PageCardView` clips to this box and offsets the room-sized page
/// holder so the measured element box fills the clip instead of the rest of the page showing around it.
struct MiniSectionCrop: Equatable {
    var element: CGRect
    var scale: CGFloat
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
        // Esc, shortcuts and clicks outside the page end it from Zigzag's side too.
        picker.monitor = TouchPress.addMonitor(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak picker] event in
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
        if !webView.bounds.contains(point) { stop() }
        return event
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
