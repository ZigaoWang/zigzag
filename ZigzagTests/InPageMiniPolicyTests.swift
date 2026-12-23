import Foundation
import Testing
@testable import Zigzag

@MainActor
struct InPageMiniPolicyTests {
    @Test func theSettingIsOffUntilTurnedOn() {
        let name = "InPageMiniPolicyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        #expect(InPageMiniSettings.isEnabled(in: defaults) == false)
        InPageMiniSettings.setEnabled(true, in: defaults)
        #expect(InPageMiniSettings.isEnabled(in: defaults))
        InPageMiniSettings.setEnabled(false, in: defaults)
        #expect(InPageMiniSettings.isEnabled(in: defaults) == false)
    }

    @Test func theToolbarHidingSettingIsOffUntilTurnedOn() {
        let name = "InPageMiniPolicyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        #expect(MiniChromeAutohide.isOn(in: defaults) == false)
        MiniChromeAutohide.setOn(true, in: defaults)
        #expect(MiniChromeAutohide.isOn(in: defaults))
        MiniChromeAutohide.setOn(false, in: defaults)
        #expect(MiniChromeAutohide.isOn(in: defaults) == false)
    }

    /// One shared choice: the standalone preference decides every standalone Mini's chrome, while an in-page Mini
    /// always overlays its chrome, whatever the preference says.
    @Test func thePreferenceChoosesStandaloneChromeAndInPageStaysOverlay() {
        #expect(MiniWindowController.chromeMode(for: .standalone, autohidesChrome: false) == .inWindow)
        #expect(MiniWindowController.chromeMode(for: .standalone, autohidesChrome: true) == .overlay)
        #expect(MiniWindowController.chromeMode(for: .inPage, autohidesChrome: false) == .overlay)
        #expect(MiniWindowController.chromeMode(for: .inPage, autohidesChrome: true) == .overlay)
    }

    @Test func docksOnlyInAFrontWindow() {
        func dock(enabled: Bool = true, key: Bool = true, visible: Bool = true,
                  mini: Bool = false, space: Bool = true) -> Bool {
            InPageMiniPolicy.shouldDock(enabled: enabled, windowIsKey: key, windowIsVisible: visible,
                                        windowIsMiniaturized: mini, windowIsOnActiveSpace: space)
        }
        #expect(dock())
        #expect(!dock(enabled: false))
        #expect(!dock(key: false))
        #expect(!dock(visible: false))
        #expect(!dock(mini: true))
        #expect(!dock(space: false))
    }
}

extension InPageMiniPolicyTests {
    @Test func lookUpRemembersClicksSeparatelyFromShiftClick() {
        let name = "LinkPreview.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        #expect(LinkPreviewPresentation.selected(in: defaults) == .popover)
        #expect(LinkPreviewPresentation.popover.activation(in: defaults) == .singleClick)
        #expect(LinkPreviewPresentation.inPageMini.activation(in: defaults) == .interactive)
        #expect(LinkPreviewPresentation.standaloneMini.activation(in: defaults) == .interactive)
        LinkPreviewPresentation.inPageMini.select(in: defaults)
        LinkPreviewPresentation.inPageMini.setActivation(.singleClick, in: defaults)
        LinkPreviewPresentation.standaloneMini.select(in: defaults)
        #expect(LinkPreviewPresentation.selected(in: defaults) == .standaloneMini)
        #expect(LinkPreviewPresentation.inPageMini.activation(in: defaults) == .singleClick)
        #expect(LinkPreviewPresentation.standaloneMini.activation(in: defaults) == .interactive)
        #expect(!InPageMiniSettings.isEnabled(in: defaults))
    }

    @Test func formerDoubleClickPreferencesKeepPageClicksInteractive() {
        let name = "LinkPreview.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        for mode in LinkPreviewPresentation.allCases {
            defaults.set("doubleClick", forKey: "LinkPreviewActivation." + mode.rawValue)
            #expect(mode.activation(in: defaults) == .interactive)
            mode.setActivation(.singleClick, in: defaults)
            #expect(mode.activation(in: defaults) == .singleClick)
        }
    }

    @Test func popupFitsTheVisiblePageAndFlipsAtTheBottom() {
        let area = CGRect(x: -1000, y: 40, width: 900, height: 740)
        let top = CGRect(x: -930, y: 710, width: 60, height: 25)
        let bottom = CGRect(x: -180, y: 55, width: 65, height: 25)
        let below = LinkPreviewHost.frame(near: top, in: area, parentSize: area.size)
        let above = LinkPreviewHost.frame(near: bottom, in: area, parentSize: area.size)
        #expect(area.contains(below) && below.maxY < top.minY)
        #expect(area.contains(above) && above.minY > bottom.maxY)
        let small = CGRect(x: 20, y: 30, width: 300, height: 200)
        #expect(small.contains(LinkPreviewHost.frame(near: .zero, in: small, parentSize: small.size)))
    }

    @Test func popupWebContentScalesBothAxesIndependentlyOfLinkPosition() {
        for parent in [CGSize(width: 1440, height: 900), CGSize(width: 480, height: 960), CGSize(width: 300, height: 200)] {
            let area = CGRect(origin: .zero, size: parent)
            for y in [area.minY, area.midY, area.maxY] {
                let link = CGRect(x: area.midX, y: y, width: 20, height: 16)
                let frame = LinkPreviewHost.frame(near: link, in: area, parentSize: parent)
                #expect(area.contains(frame))
                #expect(abs(frame.width - parent.width * 2 / 3) < 0.001)
                #expect(abs(frame.height - Tokens.Metric.miniStripHeight - parent.height * 2 / 3) < 0.001)
            }
        }
    }

    @Test func clippedPopupKeepsTheFullParentAspectRatio() {
        let parent = CGSize(width: 1200, height: 900)
        for area in [CGRect(x: 20, y: 40, width: 400, height: 900), CGRect(x: -1200, y: 0, width: 1200, height: 240)] {
            let frame = LinkPreviewHost.frame(near: .zero, in: area, parentSize: parent)
            #expect(area.contains(frame))
            let webHeight = frame.height - Tokens.Metric.miniStripHeight
            #expect(abs(frame.width / webHeight - parent.width / parent.height) < 0.001)
        }
    }
}
