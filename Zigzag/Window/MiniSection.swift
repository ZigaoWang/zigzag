import AppKit
import CoreGraphics
import Foundation
import WebKit

/// A part of a page kept in Zigzag Mini, as Firefox's Mini Window does (#784).
///
/// The Mini borrows the page's live web view and keeps only the picked element's box in view, clipped to its exact
/// rectangle. The CSS layout viewport stays the page's own: the page's `pageZoom` is set to the crop scale and its
/// frame to the viewport times that scale, while `viewScale` and `magnification` stay at 1. The page's own zoom and
/// magnification are kept on the borrow and restored when the crop ends or the page goes back to its tab.
struct MiniSection: Equatable {
    /// How to find the element in the page.
    var selector: String
    /// Its size when it was picked, in CSS pixels: the window opens to it, and a page that hasn't answered yet is
    /// scaled from it.
    var size: CGSize

    /// The range ⌘+ and ⌘− scale a section through, the zoom buttons' own steps.
    static let scaleRange: ClosedRange<Double> = 0.5...3

    /// The scale that fits an element in a room: the smaller of the two directions, so all of the element shows,
    /// clamped to the zoom buttons' range.
    static func scale(for size: CGSize, in room: CGSize) -> Double {
        guard size.width > 0, size.height > 0, room.width > 0, room.height > 0 else { return 1 }
        let fit = min(Double(room.width / size.width), Double(room.height / size.height))
        return min(max(fit, scaleRange.lowerBound), scaleRange.upperBound)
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

    /// Where the element is in the page's viewport, in CSS pixels from its top left, and the CSS layout viewport's
    /// size. The element's box is cropped and scaled from this while the page keeps its original layout width.
    static func layoutScript(for selector: String) -> String {
        """
        (function () {
          var el = document.querySelector(\(PageFilters.jsString(selector)));
          if (!el) { return null; }
          var r = el.getBoundingClientRect();
          if (r.width < 1 || r.height < 1) { return null; }
          var root = document.documentElement;
          var width = root.clientWidth, height = root.clientHeight;
          if (width < 1 || height < 1) { return null; }
          return JSON.stringify({ left: r.left, top: r.top, width: r.width, height: r.height,
                                  viewportWidth: width, viewportHeight: height });
        })()
        """
    }

    /// An element's viewport box and the CSS viewport it was measured in, or nil when the page didn't have it.
    static func place(_ answer: Any?) -> MiniSectionPlacement? {
        guard let object = decode(answer),
              let left = object["left"] as? Double, let top = object["top"] as? Double,
              let width = object["width"] as? Double, let height = object["height"] as? Double,
              let viewportWidth = object["viewportWidth"] as? Double,
              let viewportHeight = object["viewportHeight"] as? Double,
              width >= 1, height >= 1, viewportWidth >= 1, viewportHeight >= 1
        else { return nil }
        return MiniSectionPlacement(rect: CGRect(x: left, y: top, width: width, height: height),
                                    viewport: CGSize(width: viewportWidth, height: viewportHeight))
    }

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

/// An element's box in the page's viewport and the CSS layout viewport it was measured in, both in CSS pixels.
struct MiniSectionPlacement: Equatable {
    var rect: CGRect
    var viewport: CGSize
}

/// The strict crop's geometry: the element's box in viewport CSS pixels (top-left origin), the CSS viewport, and the
/// scale at which the element is shown. The card clips to the scaled element box and offsets the page inside it,
/// keeping the page's CSS viewport intact through `pageZoom`.
struct MiniSectionCrop: Equatable {
    var element: CGRect
    var viewport: CGSize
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

    /// Opens a picked section borrowed from the live page of `opener`.
    @discardableResult
    static func open(_ section: MiniSection, from url: URL?, in browser: BrowserWindowController,
                     opener: Tab) -> MiniWindowController {
        MiniWindowController.open(section: section, from: url, in: browser, opener: opener)
    }
}
