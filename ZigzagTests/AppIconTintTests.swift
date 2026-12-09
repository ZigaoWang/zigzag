import AppKit
import Testing
@testable import Zigzag

/// The Dock icon in the space's color (#681).
@MainActor @Suite(.serialized)
struct AppIconTintTests {
    private final class Window {}

    /// Runs `body` with the setting cleared, the icon normal and the Dock replaced by `sets`.
    private func withHook(_ body: (_ sets: () -> [NSImage?]) throws -> Void) rethrows {
        let saved = UserDefaults.standard.object(forKey: AppIconTint.defaultsKey)
        var sets: [NSImage?] = []
        AppIconTint.debugIconSet = { sets.append($0) }
        AppIconTint.shared.show(hue: nil)
        sets = []
        defer {
            AppIconTint.shared.show(hue: nil)
            AppIconTint.debugIconSet = nil
            UserDefaults.standard.set(saved, forKey: AppIconTint.defaultsKey)
        }
        UserDefaults.standard.removeObject(forKey: AppIconTint.defaultsKey)
        try body { sets }
    }

    /// The mean hue, in degrees, of the icon's colored pixels.
    private func meanHue(_ image: NSImage) throws -> Double {
        var rect = NSRect(x: 0, y: 0, width: 128, height: 128)
        let cg = try #require(image.cgImage(forProposedRect: &rect, context: nil, hints: nil))
        let rep = NSBitmapImageRep(cgImage: cg)
        var x = 0.0, y = 0.0
        for px in stride(from: 0, to: rep.pixelsWide, by: 2) {
            for py in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                guard let color = rep.colorAt(x: px, y: py)?.usingColorSpace(.sRGB), color.alphaComponent > 0.9,
                      color.saturationComponent > 0.25, color.brightnessComponent > 0.15 else { continue }
                let angle = Double(color.hueComponent) * 2 * .pi
                x += cos(angle)
                y += sin(angle)
            }
        }
        let degrees = atan2(y, x) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    private func distance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(d, 360 - d)
    }

    @Test func offByDefault() {
        withHook { _ in #expect(!AppIconTint.isOn) }
    }

    @Test func theKeyWindowThenTheLastFocusedThenTheFirst() {
        let a = Window(), b = Window(), c = Window()
        #expect(AppIconTint.front(key: b, lastFocused: c, open: [a, b, c]) === b)
        // None key (Zigzag behind another app, or a private window in front): the one focused last.
        #expect(AppIconTint.front(key: nil, lastFocused: c, open: [a, b, c]) === c)
        // The one focused last closed: the first window.
        #expect(AppIconTint.front(key: nil, lastFocused: c, open: [a, b]) === a)
        // None focused yet: the first window.
        #expect(AppIconTint.front(key: nil, lastFocused: nil, open: [b, a]) === b)
        #expect(AppIconTint.front(key: nil, lastFocused: nil, open: [Window]()) == nil)
    }

    @Test func aPrivateWindowHasNoSayInTheIcon() {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer {
            controller.window?.close()
            manager.invalidate()
        }
        #expect(AppIconTint.spaceOwner(controller.window) == nil)
    }

    @Test func aSpaceWithNoHueKeepsTheNormalIcon() {
        #expect(AppIconTint.hue(of: nil) == nil)
        #expect(AppIconTint.hue(of: SpaceInfo(name: "Sky", color: .sky)) == nil)
        #expect(AppIconTint.hue(of: SpaceInfo(name: "Graphite", color: .graphite)) == nil)
        #expect(AppIconTint.hue(of: SpaceInfo(name: "Fern", color: .fern)) != nil)
    }

    @Test func theIconsNavyBecomesTheSpacesAccent() throws {
        for degrees in [20, 45, 140, 330] {
            let image = try #require(AppIconTint.render(hue: Double(degrees) / 360))
            let plate = try #require(AppIconTint.plate(hue: Double(degrees) / 360).usingColorSpace(.sRGB))
            let measured = try meanHue(image)
            #expect(distance(measured, Double(plate.hueComponent) * 360) < 15, "\(degrees): \(measured)")
        }
        let original = try #require(NSImage(named: NSImage.applicationIconName))
        let own = try meanHue(original)
        #expect(distance(own, AppIconTint.iconHue * 360) < 20, "\(own)")
    }

    @Test func goldsAndOrangesAreLiftedOutOfOliveAndBrown() throws {
        for degrees in [30, 45, 60] {
            let plate = try #require(AppIconTint.plate(hue: Double(degrees) / 360).usingColorSpace(.sRGB))
            #expect(plate.brightnessComponent > 0.6, "\(degrees): \(plate)")
            #expect(plate.saturationComponent > 0.6, "\(degrees): \(plate)")
        }
    }

    @Test func aChangeOfSpaceSetsTheIconOnce() throws {
        try withHook { sets in
            let fern = try #require(AppIconTint.hue(of: SpaceInfo(name: "Fern", color: .fern)))
            AppIconTint.shared.show(hue: fern)
            #expect(sets().count == 1)
            #expect(sets().last??.size == NSSize(width: 512, height: 512))
            // The same space again, or a tab switch in it: nothing is set.
            AppIconTint.shared.show(hue: fern)
            #expect(sets().count == 1)
            let first = try #require(sets().last ?? nil)
            // Another space and back: the cached icon comes back.
            let coral = try #require(AppIconTint.hue(of: SpaceInfo(name: "Coral", color: .coral)))
            AppIconTint.shared.show(hue: coral)
            AppIconTint.shared.show(hue: fern)
            #expect(sets().count == 3)
            #expect(sets().last ?? nil === first)
        }
    }

    @Test func turningItOffPutsTheNormalIconBack() throws {
        try withHook { sets in
            let fern = try #require(AppIconTint.hue(of: SpaceInfo(name: "Fern", color: .fern)))
            AppIconTint.shared.show(hue: fern)
            AppIconTint.isOn = false
            #expect(sets().count == 2)
            #expect(sets().last! == nil)
            #expect(AppIconTint.shared.image == nil)
        }
    }

    @Test func quittingPutsTheNormalIconBack() throws {
        try withHook { sets in
            let fern = try #require(AppIconTint.hue(of: SpaceInfo(name: "Fern", color: .fern)))
            AppIconTint.shared.show(hue: fern)
            AppIconTint.shared.stop()
            #expect(sets().last! == nil)
        }
    }

    @Test func theChoiceIsKeptAndTravels() {
        withHook { _ in
            AppIconTint.isOn = true
            #expect(UserDefaults.standard.object(forKey: AppIconTint.defaultsKey) as? Bool == true)
            AppIconTint.isOn = false
        }
        #expect(SyncPreferences.keys.contains(AppIconTint.defaultsKey))
        #expect(ZigzagBackup.settingKeys.contains(AppIconTint.defaultsKey))
    }
}
