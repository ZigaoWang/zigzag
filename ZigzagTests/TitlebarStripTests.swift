import AppKit
import Testing
@testable import Zigzag

/// The shared window chrome metrics and titlebar strip layout (#863): one measured traffic-light width and height
/// used by the browser, Mini and web-app surfaces, and the same leading layout in both slim strips.
@MainActor
struct TitlebarStripTests {
    @Test func chromeMetricsMeasureTheTrafficLightSpanAndHeight() {
        let close = NSButton(title: "", target: nil, action: nil), zoom = NSButton(title: "", target: nil, action: nil)
        close.frame = NSRect(x: 10, y: 2, width: 14, height: 14)
        zoom.frame = NSRect(x: 72, y: 2, width: 14, height: 16)
        let measured = WindowChromeMetrics(close: close, zoom: zoom)
        #expect(measured.lightsX == Tokens.Sidebar.lightsX)
        #expect(measured.trafficLightsWidth == 76)
        #expect(measured.trafficLightHeight == 14)
        #expect(measured.lightsEndX == Tokens.Sidebar.lightsX + 76)
        #expect(measured.leadingControlX == measured.lightsEndX + Tokens.Space.x2)

        // Once AppKit's spacing is known it wins over frames that may be bunched up mid-move.
        let spaced = WindowChromeMetrics(close: close, zoom: zoom, spacing: 20)
        #expect(spaced.trafficLightsWidth == 20 * 2 + close.frame.width)
        zoom.frame = NSRect(x: 10, y: 2, width: 14, height: 14)
        #expect(WindowChromeMetrics(close: close, zoom: zoom).trafficLightsWidth == WindowChromeMetrics.fallbackTrafficLightsWidth)
        #expect(WindowChromeMetrics(close: nil, zoom: nil).trafficLightsWidth == WindowChromeMetrics.fallbackTrafficLightsWidth)
        #expect(WindowChromeMetrics(close: nil, zoom: nil).trafficLightHeight == WindowChromeMetrics.fallbackTrafficLightHeight)
    }

    @Test func browserWindowAndTopBarShareTheMeasuredMetrics() {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        defer { window.close() }
        let measured = WindowChromeMetrics(window: window)
        #expect(window.chromeMetrics == measured)
        #expect(window.trafficLightsWidth == measured.trafficLightsWidth)
        #expect(window.trafficLightHeight == measured.trafficLightHeight)

        let bar = TopBarView(frame: NSRect(x: 0, y: 0, width: 1000, height: TopBarView.height))
        bar.chrome = measured
        #expect(bar.trafficLightsWidth == measured.trafficLightsWidth)
        #expect(bar.lightsX == measured.lightsX)
        bar.chrome = WindowChromeMetrics(lightsX: 12, trafficLightsWidth: 0, trafficLightHeight: measured.trafficLightHeight)
        #expect(bar.trafficLightsWidth == 0)
        #expect(bar.lightsX == 12)
    }

    @Test func slimStripsShareTheMeasuredLeadingLayout() {
        let mini = MiniStripView(), web = WebAppStripView()
        // No window and no controller update: no made-up room for lights that aren't there.
        #expect(mini.trafficLightsWidth == 0 && web.trafficLightsWidth == 0)

        let lights: CGFloat = 52, width: CGFloat = 900, height = Tokens.Metric.miniStripHeight
        for strip in [mini, web] as [TitlebarStrip] {
            strip.trafficLightsWidth = lights
            strip.frame = NSRect(x: 0, y: 0, width: width, height: height)
            strip.layout()
        }
        let start = WindowChromeMetrics(lightsX: Tokens.Sidebar.lightsX, trafficLightsWidth: lights).leadingControlX
        let b = Tokens.Pane.stripButton, gap = Tokens.Pane.stripGap, y = round((height - b) / 2)
        let expectedBack = NSRect(x: start, y: y, width: b, height: b)
        #expect(mini.backButton.frame == expectedBack)
        #expect(web.back.frame == expectedBack)
        #expect(mini.forwardButton.frame.minX == start + b + gap && web.forward.frame.minX == start + b + gap)
        #expect(mini.reloadButton.frame.minX == start + 2 * (b + gap) && web.reload.frame.minX == start + 2 * (b + gap))
        // Site Controls sits in the trailing corner at the same inset as it does in Mini's strip.
        #expect(web.site.frame.maxX == width - y && web.site.frame.width == b)
    }

    @Test func stripInAWindowUsesTheMeasuredWidthBeforeTheControllerSetsIt() {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        defer { window.close() }
        let host = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = host
        let strip = WebAppStripView()
        host.addSubview(strip)
        #expect(strip.window != nil)
        #expect(strip.trafficLightsWidth == window.chromeMetrics.trafficLightsWidth)
    }
}
