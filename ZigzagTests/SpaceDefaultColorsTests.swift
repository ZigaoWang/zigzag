import AppKit
import Testing
@testable import Zigzag

/// Use Default Colors (#190): a space goes back to exactly the colors it was made with, and which those are stays
/// the same however the spaces change after.
struct SpaceDefaultColorsTests {
    /// Spaces made one after another, as `Library.addSpace` makes them.
    private func made(_ count: Int) -> [SpaceInfo] {
        var spaces: [SpaceInfo] = []
        for i in 0..<count {
            let pick = SpaceColor.next(unused: spaces.map(\.color))
            spaces.append(SpaceInfo(name: "Space \(i + 1)", color: pick, defaultColor: pick).withDefaultColors(pick))
        }
        return spaces
    }

    /// After a space is removed, a new one still gets a number no space is named with.
    @MainActor @Test func aNewSpacesNumberIsNeverOneInUse() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let first = Library.shared.addSpace()
        let second = Library.shared.addSpace()
        Library.shared.removeSpace(first.id)
        let third = Library.shared.addSpace()
        #expect(third.name != second.name)
        #expect(third.name.hasPrefix("Space "))
    }

    /// A palette color picked for a space counts as taken, though the space keeps the one it was made with (#1057).
    @MainActor @Test func aNewSpaceDoesntRepeatAColorYouPicked() throws {
        for color in SpaceColor.palette {
            #expect(color.look?.space.shownColor == color)
            #expect(color.defaultLook?.space.shownColor == color)
        }
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }
        let first = library.addSpace()
        let picked = SpaceColor.next(unused: library.spaces.map(\.shownColor))
        var look = first
        try #require(picked.look).apply(to: &look)
        library.setLook(look)
        #expect(library.space(first.id)?.color == first.color)
        #expect(library.space(first.id)?.shownColor == picked)
        #expect(library.addSpace().color != picked)
    }

    /// New Profile takes the color its space shows, not the one it was made with (#1057).
    @MainActor @Test func aSpacesOwnProfileTakesTheColorItShows() throws {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }
        let space = library.addSpace(name: "Work", color: .slate)
        let used = library.profiles.map { library.color(of: $0) }
        let next = ProfileDirectory.ownColor(for: .slate, used: used)
        // A color no profile has yet. With every one taken (profiles other suites made), the next is the same for all.
        guard let shown = SpaceColor.palette.first(where: { $0.look != nil && ![next, .slate].contains(ProfileDirectory.ownColor(for: $0, used: used)) }) else {
            #expect(Set(SpaceColor.palette.map { ProfileDirectory.ownColor(for: $0, used: used) }) == [next])
            return
        }
        var look = space
        try #require(shown.look).apply(to: &look)
        library.setLook(look)
        let own = ProfileDirectory.ownColor(for: shown, used: used)
        let made = try #require(library.addProfile(forSpace: space.id))
        #expect(made.color == own)
        #expect(library.removeProfile(made.id))
        library.finishedRemovingProfile(made.id)
    }

    @Test func defaultIsTheColorTheSpaceWasMadeWith() {
        let spaces = made(9)
        #expect(Library.defaultColors(of: spaces) == spaces.map(\.color))
        #expect(Array(spaces.prefix(3).map(\.color)) == [.slate, .fern, .coral])
    }

    @Test func useDefaultColorsPutsBackANewSpacesLook() {
        var space = SpaceInfo(name: "Work", color: .sage, defaultColor: .sage)
        space.icon = "star"
        space.bookmarks = [Bookmark(url: URL(string: "https://example.com")!, title: "Example")]
        let fresh = space
        #expect(space.hasDefaultColors(.sage))

        space.hue = 0.7
        space.tint = 0.4
        space.brightness = 0.8
        space.hue2 = 0.9
        space.brightness2 = 0.6
        space.angle = 90
        space.translucency = 0.5
        space.clearGlass = false
        space.grain = 0.3
        space.appearance = "dark"
        #expect(!space.hasDefaultColors(.sage))

        let back = space.withDefaultColors(.sage)
        #expect(back == fresh)
        #expect(back.hasDefaultColors(.sage))
        // Only the colors: its name, icon and pages stay.
        #expect(back.id == space.id && back.name == "Work" && back.icon == "star" && back.bookmarks.count == 1)
    }

    @Test func eachChangeCounts() {
        let fresh = SpaceInfo(name: "A", color: .rose, defaultColor: .rose)
        var changes: [SpaceInfo] = []
        var s = fresh; s.hue = 0.2; changes.append(s)
        s = fresh; s.brightness = 0.3; changes.append(s)
        s = fresh; s.grain = 0.4; changes.append(s)
        s = fresh; s.translucency = 0.5; changes.append(s)
        s = fresh; s.hue2 = 0.1; changes.append(s)
        s = fresh; s.color = .mint; changes.append(s)
        s = fresh; s.appearance = "light"; changes.append(s)
        for change in changes { #expect(!change.hasDefaultColors(.rose)) }
    }

    @Test func whatCantShowDoesntCount() {
        var space = SpaceInfo(name: "A", color: .sky, defaultColor: .sky)
        // A gradient's direction left from a second color that's gone, and the glass of a solid space.
        space.angle = 135
        space.clearGlass = false
        #expect(space.hasDefaultColors(.sky))
    }

    @Test func whiteGrayOrBlackDefaultMatchesAsSaved() {
        // A neutral color reads back with no tint (`upgraded`); fresh, it's the same space.
        let fresh = SpaceInfo(name: "A", color: .snow, defaultColor: .snow)
        #expect(fresh.hasDefaultColors(.snow))
        #expect(fresh.upgraded.hasDefaultColors(.snow))
    }

    @Test func presetThenDefaultGoesBack() {
        // White sets the space's color to graphite; the color it was made with is still the one that comes back.
        var spaces = made(3)
        let original = spaces[1]
        SpaceLook.white.apply(to: &spaces[1])
        #expect(spaces[1].color == .graphite)
        let color = Library.defaultColors(of: spaces)[1]
        #expect(color == .fern)
        #expect(spaces[1].withDefaultColors(color) == original)
    }

    @Test func spacesFromBeforeItWasKept() {
        // Not kept: the color it still has, or once White took it, the one a space in its place would get.
        var old = [SpaceInfo(name: "A", color: .sky), SpaceInfo(name: "B", color: .sage), SpaceInfo(name: "C", color: .sand)]
        SpaceLook.black.apply(to: &old[1])
        old[2].hue = 0.3
        #expect(Library.defaultColors(of: old) == [.sky, .sage, .sand])
    }

    @Test func keptOnceAndStable() {
        var old = [SpaceInfo(name: "A", color: .sky), SpaceInfo(name: "B", color: .sage), SpaceInfo(name: "C", color: .sand)]
        SpaceLook.white.apply(to: &old[1])
        let kept = Library.keepingDefaultColors(old)
        #expect(kept.map(\.defaultColor) == [.sky, .sage, .sand])
        // Moved first, it keeps the one it was given, not the first space's.
        let moved = [kept[1], kept[0], kept[2]]
        #expect(Library.defaultColors(of: moved) == [.sage, .sky, .sand])
        #expect(Library.keepingDefaultColors(moved).map(\.defaultColor) == [.sage, .sky, .sand])
    }

    @Test func keptColorSurvivesSaving() throws {
        let space = SpaceInfo(name: "A", color: .graphite, brightness: 0.1, defaultColor: .peach)
        let read = try JSONDecoder().decode(SpaceInfo.self, from: JSONEncoder().encode(space))
        #expect(read.defaultColor == .peach)
        #expect(Library.defaultColors(of: [read]) == [.peach])
        // A library from before has none, and still opens.
        let older = try JSONDecoder().decode(SpaceInfo.self, from: Data(#"{"id":"\#(UUID().uuidString)","name":"A","color":"mint","bookmarks":[]}"#.utf8))
        #expect(older.defaultColor == nil)
        #expect(Library.defaultColors(of: [older]) == [.mint])
    }

    /// The space editor shows a system-following space at its current shade and updates on appearance change; chosen colors stay.
    @MainActor @Test func editorShowsTheShadeTheSpaceHasNow() {
        let space = SpaceInfo(name: "Personal", color: .sky, defaultColor: .sky)
        let editor = SpaceLookEditor(space: space, defaultColor: .sky, dark: true)
        #expect(editor.shownDepth > 0.5)
        editor.follow(dark: false)
        #expect(editor.shownDepth < 0.5)
        #expect(SpaceLookEditor(space: space, defaultColor: .sky, dark: false).shownDepth == editor.shownDepth)

        var chosen = space
        chosen.brightness = 0.8
        let mine = SpaceLookEditor(space: chosen, defaultColor: .sky, dark: true)
        mine.follow(dark: false)
        #expect(abs(mine.shownDepth - 0.8) < 0.001)
    }
}

/// The palette new spaces and the editor's presets take, and the older colors existing spaces keep.
@MainActor
struct SpacePaletteTests {
    private func resolved(_ color: NSColor, dark: Bool) -> NSColor {
        var out = color
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { out = color.usingColorSpace(.sRGB) ?? color }
        return out
    }

    /// `top` laid over an opaque `ground`.
    private func laid(_ top: NSColor, over ground: NSColor) -> NSColor {
        let a = top.alphaComponent
        return NSColor(srgbRed: top.redComponent * a + ground.redComponent * (1 - a), green: top.greenComponent * a + ground.greenComponent * (1 - a),
                       blue: top.blueComponent * a + ground.blueComponent * (1 - a), alpha: 1)
    }

    /// What the glass shows under the color, blurred, over a light desktop and over a dark, busy one.
    private func glassGrounds(dark: Bool) -> [NSColor] {
        (dark ? [0.09, 0.5] : [0.96, 0.3]).map { NSColor(srgbRed: $0, green: $0, blue: $0, alpha: 1) }
    }

    @Test func aFreshSpaceIsSlateGlass() {
        let first = SpaceColor.newSpaceOrder[0]
        #expect(first == .slate)
        let space = SpaceInfo(name: "Personal", color: first, defaultColor: first).withDefaultColors(first)
        #expect(space.isSeeThrough && space.clearGlass == nil)
        #expect(abs(space.seeThrough - first.paletteLook!.seeThrough) < 0.001)
        // It follows the Mac: a clear, barely cool glass by day, deep slate at night.
        #expect(space.brightness == nil && space.readableAppearance == nil && space.appearance == nil)
        #expect(space.dayDepth == 0.09 && space.nightDepth == 0.94 && space.hue2 == nil)
        let day = resolved(space.background, dark: false), night = resolved(space.background, dark: true)
        #expect(Brand.relativeLuminance(day) > 0.6 && Brand.relativeLuminance(night) < 0.06)
        #expect(day.saturationComponent > 0.02 && day.saturationComponent < 0.12)
        #expect(day.blueComponent > day.redComponent)
        #expect(space.hasDefaultColors(first))
        #expect(SpaceLook.curated(first).matches(space))
        // The Slate in the row keeps one depth, a choice of its own.
        #expect(!SpaceLook.presets.contains { $0.matches(space) })
        #expect(first.look!.space.readableAppearance == "light")
    }

    /// A palette color that is deep by day too keeps a dark window, one light at night too keeps a light one (a deep
    /// coral or yellow reads as brown); the rest follow the Mac.
    @Test func aNewSpaceTakesItsColorsModeWhereItHasOne() {
        func fresh(_ color: SpaceColor) -> SpaceInfo { SpaceInfo(name: "S", color: color, defaultColor: color).withDefaultColors(color) }
        #expect(fresh(.smoke).readableAppearance == "dark")
        #expect(fresh(.citron).readableAppearance == "light" && fresh(.coral).readableAppearance == "light")
        #expect(fresh(.fern).readableAppearance == nil && fresh(.red).readableAppearance == nil)
        // Richer than a custom color goes, and saved that way.
        #expect(fresh(.red).tintAmount > 1.3)
    }

    @Test func sidebarAppearanceCanFollowTheMacWithoutChangingSavedShades() throws {
        let defaults = UserDefaults.standard, key = SidebarAppearance.key
        let saved = defaults.object(forKey: key)
        defer { defaults.set(saved, forKey: key); SidebarAppearance.reload() }
        defaults.removeObject(forKey: key)
        SidebarAppearance.reload()
        #expect(SidebarAppearance.current == .perSpace)
        let coral = SpaceInfo(name: "Day", color: .coral).withDefaultColors(.coral)
        let smoke = SpaceInfo(name: "Night", color: .smoke).withDefaultColors(.smoke)
        var fixed = SpaceInfo(name: "Gradient", color: .fern)
        fixed.hue = 0.3
        fixed.hue2 = 0.6
        fixed.brightness = 0.1
        fixed.brightness2 = 0.3
        #expect(coral.frameAppearance == .aqua && smoke.frameAppearance == .darkAqua)
        let gradient = try #require(fixed.frameColor2)
        SidebarAppearance.choose(.system)
        for space in [coral, smoke, fixed, SpaceLook.black.space] {
            #expect(space.frameAppearance == nil)
            for color in [space.frameBackground, space.frameBackground2].compactMap({ $0 }) {
                #expect(Brand.relativeLuminance(resolved(color, dark: false)) > 0.4)
                #expect(Brand.relativeLuminance(resolved(color, dark: true)) < 0.1)
            }
        }
        #expect(fixed.readableAppearance == "light")
        #expect(coral.hasDefaultColors(.coral) && smoke.hasDefaultColors(.smoke))
        SidebarAppearance.choose(.light)
        #expect(smoke.frameAppearance == .aqua)
        SidebarAppearance.choose(.dark)
        #expect(coral.frameAppearance == .darkAqua && fixed.frameAppearance == .darkAqua)
        #expect(defaults.string(forKey: key) == SidebarAppearance.dark.rawValue)
        #expect(SyncPreferences.keys.contains(key) && ZigzagBackup.settingKeys.contains(key))
        SidebarAppearance.choose(.perSpace)
        #expect(coral.frameAppearance == .aqua && smoke.frameAppearance == .darkAqua)
        #expect(fixed.frameColor2 == gradient)
    }

    /// The 0.9.4 betas' palette names read as the colors that took their place.
    @Test func theBetasPaletteNamesReadAsTheNewColors() throws {
        for (old, new) in ["lagoon": SpaceColor.slate, "sunset": .coral, "dusk": .navy, "citrus": .citron, "midnight": .navy,
                           "petrol": .pine, "forest": .pine, "merlot": .red, "watermelon": .coral, "fuchsia": .pink, "volt": .fern,
                           "lilac": .iris, "seafoam": .seafoam, "dune": .stone] {
            #expect(SpaceColor.named(old) == new, "\(old)")
            let json = #"{"name":"A","color":"sky","paletteColor":"\#(old)","paletteDefaultColor":"\#(old)","bookmarks":[]}"#
            let space = try JSONDecoder().decode(SpaceInfo.self, from: Data(json.utf8))
            #expect(space.color == new && space.defaultColor == new, "\(old)")
        }
    }

    @Test func existingSpacesKeepTheirColors() throws {
        // A space saved before the palette reads back exactly as it was: the same color, solid.
        let json = #"{"id":"\#(UUID().uuidString)","name":"A","color":"sky","bookmarks":[]}"#
        let old = try JSONDecoder().decode(SpaceInfo.self, from: Data(json.utf8)).upgraded
        let kept = Library.keepingDefaultColors([old])[0]
        #expect(kept.color == .sky && kept.defaultColor == .sky && !kept.isSeeThrough && kept.brightness == nil)
        for dark in [false, true] {
            let tone = dark ? SpaceColor.tone(hue: 0.585, lightness: Tokens.Frame.darkLightness, chroma: Tokens.Frame.darkChroma * 0.78)
                : SpaceColor.tone(hue: 0.585, lightness: Tokens.Frame.lightness, chroma: Tokens.Frame.chroma * 0.78)
            #expect(resolved(kept.background, dark: dark) == resolved(tone, dark: false))
        }
        // Use Default Colors on an older color stays one solid color following the Mac.
        let back = SpaceInfo(name: "B", color: .sage).withDefaultColors(.sage)
        #expect(!back.isSeeThrough && back.brightness == nil && back.hue == nil)
        for color in SpaceColor.legacyAll { #expect(color.look == nil) }
        // Older spaces whose color is gone still get back what they were made with then.
        var spaces = [SpaceInfo(name: "A", color: .sky), SpaceInfo(name: "B", color: .sage)]
        SpaceLook.black.apply(to: &spaces[1])
        #expect(Library.defaultColors(of: spaces) == [.sky, .sage])
    }

    @Test func profilesKeepTheOlderColors() {
        #expect(ProfileDirectory.ownColor(for: .sage, used: []) == .sage)
        #expect(SpaceColor.legacy.contains(ProfileDirectory.ownColor(for: .slate, used: [])))
        #expect(SpaceColor.legacyNext(unused: []) == .sky)
    }

    @Test func thePaletteIsDistinctGlass() {
        let looks = SpaceColor.palette.compactMap(\.look)
        #expect(looks.count == 17)
        #expect(looks.allSatisfy { (0.6...0.8).contains($0.seeThrough) && $0.clearTint })
        // Light tints of glass, but for two deep ones, and at most three gradients, each a small drift of one hue.
        let spaces = looks.map(\.space)
        #expect(spaces.filter { $0.readableAppearance == "dark" }.map(\.name) == [SpaceColor.smoke.name, SpaceColor.navy.name])
        #expect(spaces.filter { $0.readableAppearance == "light" }.count == looks.count - 2)
        let gradients = looks.filter { $0.hue2 != nil }
        #expect(gradients.count <= 3)
        func okHue(_ h: Double) -> Double { SpaceColor.okHue(h) * 180 / .pi }
        for look in gradients {
            let d = abs(okHue(look.hue) - okHue(look.hue2!)).truncatingRemainder(dividingBy: 360)
            #expect(min(d, 360 - d) <= 20, "\(look.name)")
        }
        // Neutrals lead the editor's row, white among them, then the washes.
        #expect(SpaceLook.presets.prefix(4).map(\.name) == SpaceColor.neutrals.map(\.name) + [SpaceLook.white.name])
        #expect(SpaceLook.presets.dropFirst(4).prefix(SpaceColor.washes.count).map(\.name) == SpaceColor.washes.map(\.name))
        func lab(_ c: NSColor) -> (l: Double, a: Double, b: Double) {
            OKLab.lab(r: OKLab.decode(c.redComponent), g: OKLab.decode(c.greenComponent), b: OKLab.decode(c.blueComponent))
        }
        for (a, b) in zip(spaces, spaces.dropFirst()) {
            // Both ends, so a gradient that starts at a neighbor's color still tells apart by where it goes.
            var distance = 0.0
            for (x, y) in [(a.background, b.background), (a.background2 ?? a.background, b.background2 ?? b.background)] {
                let p = lab(resolved(x, dark: false)), q = lab(resolved(y, dark: false))
                distance += ((p.l - q.l) * (p.l - q.l) + (p.a - q.a) * (p.a - q.a) + (p.b - q.b) * (p.b - q.b)).squareRoot()
            }
            #expect(distance > 0.03, "\(a.name) and \(b.name): \(distance)")
        }
    }

    /// The washes are near-white glass with a faint tint of their own, for a preset only: new spaces don't get them.
    @Test func theWashesAreFaintTintsNearWhite() {
        for color in SpaceColor.washes {
            let space = color.look!.space
            let day = resolved(space.background, dark: false)
            #expect(Brand.relativeLuminance(day) > 0.75, "\(color)")
            #expect(day.saturationComponent > 0.03 && day.saturationComponent < 0.15, "\(color)")
            #expect(space.readableAppearance == "light", "\(color)")
            #expect(!SpaceColor.newSpaceOrder.contains(color))
        }
    }

    /// The editor's swatches, the presets, fill whole rows.
    @Test func theEditorsSwatchesFillWholeRows() {
        #expect(SpaceLookEditor.tileCount % SpaceLookEditor.columns == 0)
    }

    /// Primary text at 4.5:1 or more on every preset, in the mode its window takes, and on what new spaces get in both
    /// modes: on the solid color, on the glass over a light and a dark desktop, and on the selected tab's card.
    @Test func everyPresetKeepsTextReadable() {
        let looks = SpaceLook.presets.map { ($0, $0.space.readableAppearance == "dark") }
            + SpaceColor.palette.compactMap(\.defaultLook).flatMap { look in
                look.space.readableAppearance.map { [(look, $0 == "dark")] } ?? [(look, false), (look, true)]
            }
        for (look, dark) in looks {
            let space = look.space
            let text = resolved(Brand.Theme.of(space).rowInk, dark: dark)
            var grounds = [resolved(space.background, dark: dark)] + (space.background2.map { [resolved($0, dark: dark)] } ?? [])
            if look.seeThrough > 0 {
                // Solid with Reduce Transparency: the space's own ink on its own color.
                var opaque = space
                opaque.translucency = nil
                let ink = resolved(Brand.Theme.of(opaque).rowInk, dark: dark)
                for ground in grounds { #expect(Brand.contrast(laid(ink, over: ground), ground) >= 4.5, "\(look.name) solid \(dark)") }
                grounds = [space.frameColor, space.frameColor2].compactMap { $0 }.flatMap { tint in
                    glassGrounds(dark: dark).map { laid(resolved(tint, dark: dark), over: $0) }
                }
            }
            let card = resolved(Tokens.Chrome.card, dark: dark)
            for ground in grounds {
                let ratio = Brand.contrast(laid(text, over: ground), ground)
                #expect(ratio >= 4.5, "\(look.name) \(dark ? "dark" : "light"): \(String(format: "%.2f", ratio)):1")
                let tab = laid(card, over: ground)
                #expect(Brand.contrast(laid(text, over: tab), tab) >= 4.5, "\(look.name) tab \(dark)")
            }
        }
    }
}

extension SpacePaletteTests {
    /// The palette's glass tints the desktop with the color as it is, light by day: clear, never a grayed veil. Deep
    /// at night it covers a little more, so light text holds over a light desktop.
    /// Low Power Mode frosts all glass (`SpaceInfo.usesClearGlass`), so it runs only with it off.
    @Test(.disabled(if: ProcessInfo.processInfo.isLowPowerModeEnabled, "Low Power Mode frosts the glass"))
    func thePalettesGlassIsClear() {
        // The power source can change mid-run; the check is only meaningful while nothing frosts the glass.
        guard !PowerSaving.isOn else { return }
        func resolved(_ color: NSColor, dark: Bool) -> NSColor {
            var out = color
            NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { out = color.usingColorSpace(.sRGB) ?? color }
            return out
        }
        for look in SpaceLook.presets where look.seeThrough > 0 {
            let space = look.space
            #expect(space.clearTint == true, "\(look.name)")
            let dark = space.readableAppearance == "dark"
            let frame = resolved(space.frameColor, dark: dark), color = resolved(space.background, dark: dark)
            // Its own color, not leaning toward its dot.
            #expect(abs(frame.redComponent - color.redComponent) < 0.002 && abs(frame.blueComponent - color.blueComponent) < 0.002, "\(look.name)")
            if dark {
                #expect(abs(frame.alphaComponent - Tokens.Frame.clearNightCover) < 0.001, "\(look.name)")
            } else {
                #expect(frame.alphaComponent <= 0.5 && Brand.relativeLuminance(color) > 0.5, "\(look.name)")
            }
        }
        // A custom color on glass is as it was.
        var custom = SpaceInfo(name: "C", color: .sky)
        custom.hue = 0.6
        custom.brightness = 0.2
        custom.translucency = 0.7
        #expect(custom.clearTint == nil)
        let frame = resolved(custom.frameColor, dark: false)
        #expect(abs(frame.alphaComponent - (1 - 0.75 * 0.7)) < 0.001)
        #expect(Brand.relativeLuminance(frame.withAlphaComponent(1)) < Brand.relativeLuminance(resolved(custom.background, dark: false)))
    }

    /// A preset with a finish brings it, and a plain one takes it off.
    @Test func aPresetBringsItsFinishAndAPlainOneTakesItOff() {
        let stone = SpaceLook.presets.first { $0.name == SpaceColor.stone.name }!
        let slate = SpaceLook.presets.first { $0.name == SpaceColor.slate.name }!
        var space = SpaceInfo(name: "S", color: .sky)
        stone.apply(to: &space)
        #expect(space.grain == 0.5 && space.texture == "linen" && stone.matches(space))
        slate.apply(to: &space)
        #expect(space.grain == nil && space.texture == nil && slate.matches(space) && !stone.matches(space))
        let finished = SpaceLook.presets.filter { $0.grain > 0 }.map(\.name)
        #expect(finished == [SpaceColor.stone, .smoke, .coral].map(\.name))
        // A new space of the color has it too, and Use Default Colors gives it back.
        let fresh = SpaceInfo(name: "S", color: .smoke, defaultColor: .smoke).withDefaultColors(.smoke)
        #expect(fresh.grain == 0.5 && fresh.texture == nil && fresh.hasDefaultColors(.smoke))
    }

    /// A space saved in one of the betas' palette looks, picked or new, takes the clear glass; grain of its own stays.
    @Test func theBetasLooksTakeTheClearGlass() throws {
        for color in SpaceColor.palette {
            let earlier = color.earlierLook!
            var picked = SpaceInfo(name: "P", color: .sky)
            SpaceLook.palette(color, earlier, following: false, clear: false).apply(to: &picked)
            #expect(color.look!.matches(picked.upgraded), "\(color)")
            var made = SpaceInfo(name: "N", color: color, defaultColor: color)
            SpaceLook.palette(color, earlier, following: true, clear: false).apply(to: &made)
            #expect(made.upgraded.hasDefaultColors(color), "\(color)")
        }
        var grainy = SpaceInfo(name: "G", color: .sky)
        SpaceLook.palette(.slate, SpaceColor.slate.earlierLook!, following: false, clear: false).apply(to: &grainy)
        grainy.grain = 0.3
        let up = grainy.upgraded
        #expect(up.clearTint == true && up.grain == 0.3 && up.seeThrough == SpaceColor.slate.paletteLook!.seeThrough)
        // A custom color on glass is left alone.
        var custom = SpaceInfo(name: "C", color: .sky)
        custom.hue = 0.57
        custom.brightness = 0.16
        custom.translucency = 0.55
        #expect(custom.upgraded == custom)
    }
}

/// The color wheel's two knobs, for a gradient: each one takes a press and follows a drag.
@MainActor
struct ColorWheelDragTests {
    private func wheel(_ spots: [ColorWheel.Spot], selected: Int = 0) -> ColorWheel {
        let wheel = ColorWheel(frame: NSRect(x: 0, y: 0, width: 276, height: 200))
        wheel.show(spots, depths: spots.map { _ in 0.3 }, selected: selected, animated: false)
        return wheel
    }

    private let gradient = [ColorWheel.Spot(hue: 0.9, amount: 0.5), ColorWheel.Spot(hue: 0.6, amount: 1)]

    @Test func eitherKnobTakesThePress() {
        for index in 0..<2 {
            let wheel = wheel(gradient)
            let grab = wheel.press(at: wheel.point(gradient[index]))
            #expect(grab.index == index)
            #expect(!grab.moved)
            #expect(wheel.selected == index)
        }
    }

    /// Pale colors sit near the middle, their knobs close together: a press on either one takes that one.
    @Test func closeKnobsEachTakeTheirPress() {
        let close = [ColorWheel.Spot(hue: 0.6, amount: 0.1), ColorWheel.Spot(hue: 0.82, amount: 0.1)]
        for selected in 0..<2 {
            for index in 0..<2 {
                let wheel = wheel(close, selected: selected)
                let a = wheel.point(close[index]), b = wheel.point(close[1 - index])
                // On its center, and on its far side from the other knob.
                let far = CGPoint(x: a.x + (a.x - b.x) * 0.4, y: a.y + (a.y - b.y) * 0.4)
                #expect(wheel.press(at: a).index == index)
                #expect(self.wheel(close, selected: selected).press(at: far).index == index)
            }
        }
    }

    @Test func theSecondKnobFollowsADrag() {
        let wheel = wheel(gradient)
        var changes: [(Int, ColorWheel.Spot, Bool)] = []
        wheel.onChange = { changes.append(($0, $1, $2)) }
        let start = wheel.point(gradient[1])
        // Grabbed a little off its center.
        var grab = wheel.press(at: CGPoint(x: start.x + 4, y: start.y - 3))
        let target = wheel.point(ColorWheel.Spot(hue: 0.25, amount: 0.6))
        wheel.drag(&grab, to: CGPoint(x: target.x + 4, y: target.y - 3))
        wheel.release(grab, at: CGPoint(x: target.x + 4, y: target.y - 3))
        #expect(abs(wheel.spots[1].hue - 0.25) < 0.01)
        #expect(abs(wheel.spots[1].amount - 0.6) < 0.01)
        #expect(wheel.spots[0] == gradient[0])
        #expect(changes.allSatisfy { $0.0 == 1 })
        #expect(changes.last?.2 == true)
    }

    @Test func aDragStaysOnTheWheel() {
        let wheel = wheel(gradient, selected: 1)
        var grab = wheel.press(at: wheel.point(gradient[1]))
        wheel.drag(&grab, to: CGPoint(x: -500, y: 900))
        #expect(wheel.spots[1].amount == 1)
        #expect(wheel.bounds.insetBy(dx: 12, dy: 12).contains(wheel.point(wheel.spots[1])))
    }

    @Test func aClickOffTheKnobsBringsTheSelectedOne() {
        let wheel = wheel(gradient, selected: 1)
        let spot = ColorWheel.Spot(hue: 0.1, amount: 0.8)
        let grab = wheel.press(at: wheel.point(spot))
        #expect(grab.index == 1 && grab.moved)
        wheel.release(grab, at: wheel.point(spot))
        #expect(abs(wheel.spots[1].hue - 0.1) < 0.01)
        #expect(wheel.spots[0] == gradient[0])
    }

    /// A palette color moved on the wheel becomes a custom color, off the palette's clear glass.
    @Test func aWheelColorLeavesThePalettesGlass() throws {
        var space = SpaceInfo(name: "School", color: .sky)
        try #require(SpaceColor.azure.look).apply(to: &space)
        #expect(space.clearTint == true)
        let editor = SpaceLookEditor(space: space, defaultColor: .sky, dark: false)
        editor.frame = NSRect(x: 0, y: 0, width: 276, height: 600)
        editor.layoutSubtreeIfNeeded()
        let wheel = try #require(editor.subviews.compactMap { $0 as? ColorWheel }.first)
        var grab = wheel.press(at: wheel.point(wheel.spots[0]))
        let target = wheel.point(ColorWheel.Spot(hue: 0.3, amount: 0.7))
        wheel.drag(&grab, to: target)
        wheel.release(grab, at: target)
        #expect(abs((editor.look.hue ?? 0) - 0.3) < 0.01)
        #expect(editor.look.clearTint == nil)
    }

    /// In the editor, dragging the second knob changes the gradient's second color and keeps it there.
    @Test func theEditorKeepsTheSecondColor() throws {
        var space = SpaceInfo(name: "School", color: .sky)
        space.hue = 0.9
        space.tint = 0.5
        space.brightness = 0.2
        space.hue2 = 0.6
        space.brightness2 = 0.36
        let editor = SpaceLookEditor(space: space, defaultColor: .sky, dark: false)
        editor.frame = NSRect(x: 0, y: 0, width: 276, height: 600)
        editor.layoutSubtreeIfNeeded()
        let wheel = try #require(editor.subviews.compactMap { $0 as? ColorWheel }.first)
        var grab = wheel.press(at: wheel.point(wheel.spots[1]))
        #expect(grab.index == 1)
        let target = wheel.point(ColorWheel.Spot(hue: 0.3, amount: 0.7))
        wheel.drag(&grab, to: target)
        wheel.release(grab, at: target)
        #expect(abs((editor.look.hue2 ?? 0) - 0.3) < 0.01)
        #expect(abs(wheel.spots[1].hue - 0.3) < 0.01)
        #expect(abs((editor.look.hue ?? 0) - 0.9) < 0.001)
    }

    /// Every control stays where it is whatever the space is: one color or two, solid or see-through, grainy or not.
    /// What doesn't apply is turned off instead of taken away.
    @Test func theEditorKeepsEveryControlInPlace() throws {
        func editor(_ change: (inout SpaceInfo) -> Void) -> SpaceLookEditor {
            var space = SpaceInfo(name: "School", color: .slate)
            space.hue = 0.6
            space.brightness = 0.3
            change(&space)
            let editor = SpaceLookEditor(space: space, defaultColor: .slate, dark: false)
            editor.frame = NSRect(x: 0, y: 0, width: 276, height: editor.preferredHeight)
            editor.layoutSubtreeIfNeeded()
            return editor
        }
        let plain = editor { _ in }
        let gradient = editor { $0.hue2 = 0.8; $0.brightness2 = 0.4 }
        let seeThrough = editor { $0.translucency = 1; $0.grain = 0.5 }
        for other in [gradient, seeThrough] {
            #expect(other.preferredHeight == plain.preferredHeight)
            #expect(other.debugFrames == plain.debugFrames)
        }
        #expect(!plain.debugState.dialOn && gradient.debugState.dialOn)
        #expect(!plain.debugState.glassOn && seeThrough.debugState.glassOn)
        // Adding a second color in place moves nothing either.
        plain.debugToggleSecondColor()
        plain.layoutSubtreeIfNeeded()
        #expect(plain.debugFrames == seeThrough.debugFrames)
        #expect(plain.debugState.dialOn)
        // Default colors ring their palette color and turn Use Default Colors off.
        #expect(plain.debugState.defaultsOn)
        plain.useDefaultColors()
        // Slate leads the presets.
        #expect(plain.debugState.swatch == 0)
        #expect(!plain.debugState.defaultsOn)
    }

    /// Use Default Colors' words start on the edge the labels' do.
    @Test func useDefaultColorsLinesUpWithTheLabels() throws {
        let editor = SpaceLookEditor(space: SpaceInfo(name: "School", color: .slate), defaultColor: .slate, dark: false)
        editor.frame = NSRect(x: 0, y: 0, width: 276, height: editor.preferredHeight)
        editor.layoutSubtreeIfNeeded()
        let button = try #require(editor.subviews.compactMap { $0 as? TextButton }.first)
        let label = try #require(editor.subviews.compactMap { $0 as? Label }.first)
        #expect(abs(button.frame.minX + button.textInset - (label.frame.minX + Label.inset)) < 0.5)
    }
}

/// Where the space editor opens: at what opened it, always inside the window.
@MainActor
struct SpaceEditorPlacementTests {
    @Test func risesFromTheBottomAndHangsFromTheTop() {
        // The space's name near the top, a space dot or the + at the bottom.
        #expect(!SpaceEditorPanel.rises(from: NSRect(x: 0, y: 120, width: 200, height: 40), in: 820))
        #expect(SpaceEditorPanel.rises(from: NSRect(x: 0, y: 780, width: 20, height: 20), in: 820))
    }

    @Test func staysInTheWindow() {
        let top = SpaceEditorPanel.topMargin, bottom = SpaceEditorPanel.bottomMargin
        #expect(SpaceEditorPanel.clampedTop(100, height: 300, in: 820) == 100)
        // Hanging from a row near the bottom, it moves up to fit.
        #expect(SpaceEditorPanel.clampedTop(700, height: 300, in: 820) == 820 - 300 - bottom)
        // Rising from a dot past the top, it moves down.
        #expect(SpaceEditorPanel.clampedTop(-200, height: 600, in: 820) == top)
        // Taller than the window: the top shows.
        #expect(SpaceEditorPanel.clampedTop(50, height: 900, in: 820) == top)
    }

    /// In the smallest window, and in a short Settings one, the name and Profile stay put and the rest scrolls.
    @Test(arguments: [400.0, 460, 640, 900]) func everythingCanBeReachedInAShortWindow(height: Double) throws {
        let space = try #require(Library.shared.spaces.first).id
        let host = FlippedView(frame: NSRect(x: 0, y: 0, width: 700, height: height))
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        let anchor = NSView(frame: NSRect(x: 500, y: 60, width: 20, height: 20))
        host.addSubview(anchor)
        let panel = SpaceEditorPanel(spaceID: space, controller: nil)
        panel.show(in: host, below: anchor)
        defer { panel.close() }
        panel.layoutSubtreeIfNeeded()
        #expect(panel.frame.minY >= SpaceEditorPanel.topMargin && panel.frame.maxY <= height - SpaceEditorPanel.bottomMargin + 0.5)
        let profile = try #require(panel.selfAndDescendants(of: DropdownButton.self).first)
        #expect(abs(panel.bounds.maxY - profile.frame.maxY - Tokens.Space.x3) < 0.5)
        let scroll = try #require(panel.selfAndDescendants(of: NSScrollView.self).first)
        #expect(scroll.frame.maxY < profile.frame.minY)
        let content = try #require(scroll.documentView), editor = try #require(content.subviews.first { $0 is SpaceLookEditor })
        #expect(scroll.hasVerticalScroller == (panel.contentHeight > panel.frame.height + 0.5))
        // Its last control, scrolled to.
        let last = try #require(editor.subviews.filter { !$0.isHidden }.max { $0.frame.maxY < $1.frame.maxY })
        last.scrollToVisible(last.bounds)
        #expect(scroll.contentView.bounds.contains(last.convert(last.bounds, to: content).intersection(content.bounds)))
        // A window made taller again gives it its room back.
        host.setFrameSize(NSSize(width: 700, height: 1000))
        panel.layoutSubtreeIfNeeded()
        #expect(abs(panel.frame.height - panel.contentHeight) < 0.5 && !scroll.hasVerticalScroller)
    }

    @Test func theWheelShrinksInAShortWindow() {
        #expect(SpaceEditorPanel.wheelHeight(overflow: -50) == ColorWheel.fullHeight)
        #expect(SpaceEditorPanel.wheelHeight(overflow: 30) == ColorWheel.fullHeight - 30)
        #expect(SpaceEditorPanel.wheelHeight(overflow: 500) == ColorWheel.minimumHeight)
    }
}

/// The space editor open in a window: what closes it, the name typed in it, and what ⌘Z takes back.
@MainActor
struct SpaceEditorTests {
    /// A window on a space of its own called Work, off screen and out of the pointer's way.
    private func inWindow(_ body: (BrowserWindowController, UUID) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        let space = Library.shared.addSpace(name: "Work", color: .slate).id
        let manager = TabManager(spaceID: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 780))
        defer {
            SpaceEditorPanel.current?.close()
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(before)
        }
        let window = try #require(controller.window)
        window.orderBack(nil)
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        try #require(await until { controller.sidebar.dot(for: space) != nil })
        window.layoutIfNeeded()
        try await body(controller, space)
    }

    private func until(_ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return condition()
    }

    /// A click in the middle of `view`: the open editor hears the press first, as its monitor does, then the window.
    static func click(_ view: NSView, count: Int = 1) throws {
        let window = try #require(view.window)
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
            if type == .leftMouseDown { _ = SpaceEditorPanel.current?.handle(event) }
            window.sendEvent(event)
        }
    }

    /// A window made narrower or wider: the editor stays beside the sidebar, on either side, and inside the window.
    @Test(arguments: [false, true]) func itStaysBesideTheSidebarAsTheWindowResizes(onRight: Bool) async throws {
        try await inWindow { controller, space in
            let root = controller.root, window = try #require(controller.window)
            root.setSidebarOnRight(onRight, animated: false)
            root.layoutSubtreeIfNeeded()
            SpaceEditorPanel.toggle(spaceID: space, in: controller)
            let editor = try #require(SpaceEditorPanel.current)
            for width in [1400.0, 720, 1000] {
                window.setFrame(NSRect(x: -6000, y: 200, width: width, height: 780), display: false)
                window.layoutIfNeeded()
                let sidebar = root.sidebarContainer.frame, gap = onRight ? sidebar.minX - editor.frame.maxX : editor.frame.minX - sidebar.maxX
                #expect(abs(gap - Tokens.Space.x2) < 0.5, "\(gap) at \(width)")
                #expect(root.overlay.bounds.contains(editor.frame))
            }
        }
    }

    /// A second click on the dot puts the editor away, and a double-click leaves it open (#1057).
    @Test func itsSpacesDotClosesIt() async throws {
        try await inWindow { controller, space in
            let dot = try #require(controller.sidebar.dot(for: space))
            try Self.click(dot)
            #expect(SpaceEditorPanel.current?.spaceID == space)
            try Self.click(dot)
            #expect(SpaceEditorPanel.current == nil)
            for _ in 0..<2 {
                try Self.click(dot)
                try Self.click(dot, count: 2)
                #expect(SpaceEditorPanel.current?.spaceID == space)
            }
        }
    }

    /// A finger held on `view` with the editor open: its landing leaves the editor, its menu closes it, and Edit Space…
    /// opens it again.
    private func holdFinger(on view: InteractiveView, editing space: UUID) throws {
        let window = try #require(view.window)
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let landing = try #require(TouchPress.mouseDown(at: point, in: window))
        _ = SpaceEditorPanel.current?.handle(landing)
        #expect(SpaceEditorPanel.current?.spaceID == space)
        let held = try #require(TouchGestures.rightMouseDown(at: point, in: window))
        let menu = try #require(view.onRightClick?(held))
        #expect(SpaceEditorPanel.current == nil)
        let edit = try #require(menu.items.firstIndex { $0.title == "Edit Space…" })
        menu.performActionForItem(at: edit)
        #expect(SpaceEditorPanel.current?.spaceID == space)
    }

    /// A finger held on the space's dot, or on its row in Settings, has the menu a right-click has there (#1057).
    @Test func aFingersMenuClosesItToo() async throws {
        try await inWindow { controller, space in
            let dot = try #require(controller.sidebar.dot(for: space) as? SpaceDotView)
            try Self.click(dot)
            try holdFinger(on: dot, editing: space)
        }
        try inSettings { row in
            try Self.click(row)
            try holdFinger(on: row, editing: row.spaceID)
        }
    }

    /// Only the dot of the space you're in: another's closes the editor and goes there, and carrying a dot closes it.
    @Test func anotherSpacesDotClosesItAndGoesThere() async throws {
        try await inWindow { controller, space in
            let other = Library.shared.addSpace(name: "Play").id, sidebar = controller.sidebar
            try #require(await until { sidebar.dot(for: other) != nil })
            controller.window?.layoutIfNeeded()
            try Self.click(try #require(sidebar.dot(for: space)))
            #expect(SpaceEditorPanel.current != nil)
            let place = try #require(Library.shared.yourSpaces.firstIndex { $0.id == space })
            sidebar.debugSpaceDrag("begin \(place)")
            #expect(SpaceEditorPanel.current == nil)
            sidebar.debugSpaceDrag("cancel")
            try Self.click(try #require(sidebar.dot(for: space)))
            #expect(SpaceEditorPanel.current != nil)
            try Self.click(try #require(sidebar.dot(for: other)))
            #expect(SpaceEditorPanel.current == nil)
            #expect(controller.tabManager.currentSpaceID == other)
        }
    }

    /// The row in Settings › Spaces of a space called Work, in a window off screen.
    private func inSettings(_ body: (SpaceSettingsRow) throws -> Void) throws {
        let before = Library.shared.snapshot
        let space = Library.shared.addSpace(name: "Work")
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 500, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            SpaceEditorPanel.current?.close()
            window.close()
            Library.shared.restore(before)
        }
        let row = SpaceSettingsRow(space: space)
        row.frame = NSRect(x: 40, y: 800, width: 420, height: 56)
        window.contentView?.addSubview(row)
        window.orderBack(nil)
        window.layoutIfNeeded()
        try body(row)
    }

    /// The row in Settings › Spaces that opened it closes it (#1057).
    @Test func itsRowInSettingsClosesIt() throws {
        try inSettings { row in
            try Self.click(row)
            #expect(SpaceEditorPanel.current?.spaceID == row.spaceID)
            try Self.click(row)
            #expect(SpaceEditorPanel.current == nil)
            try Self.click(row)
            try Self.click(row, count: 2)
            #expect(SpaceEditorPanel.current?.spaceID == row.spaceID)
        }
    }

    /// The editor open on `space`, laid out.
    private func open(_ space: UUID, in controller: BrowserWindowController) throws -> SpaceEditorPanel {
        SpaceEditorPanel.toggle(spaceID: space, in: controller)
        let editor = try #require(SpaceEditorPanel.current)
        editor.layoutSubtreeIfNeeded()
        return editor
    }

    /// Deleted letter by letter, the name isn't left at its first one, nor is the profile made for the space (#1057).
    @Test func anEmptiedNameIsTheOneItHad() async throws {
        try await inWindow { controller, space in
            let library = Library.shared
            var editor = try open(space, in: controller)
            for typed in ["Wor", "Wo", "W", ""] { editor.debugType(typed) }
            editor.close()
            #expect(library.space(space)?.name == "Work")
            #expect(!controller.sidebarUndo.canUndo)

            editor = try open(space, in: controller)
            // Another profile may already have the space's name.
            let profileName = ProfileDirectory.freshName("Work", taken: library.profiles.map(\.displayName))
            editor.debugNewProfile()
            let made = library.profileID(ofSpace: space)
            defer {
                _ = library.removeProfile(made)
                library.finishedRemovingProfile(made)
            }
            #expect(library.directory.profile(made)?.name == profileName)
            for typed in ["W", ""] { editor.debugType(typed) }
            editor.close()
            #expect(library.space(space)?.name == "Work" && library.directory.profile(made)?.name == profileName)
        }
    }

    /// Renamed on another Mac or in another window meanwhile: the open editor shows it, and closing keeps it (#1057).
    @Test func aNameGivenElsewhereShowsAndStays() async throws {
        try await inWindow { controller, space in
            let library = Library.shared
            var editor = try open(space, in: controller)
            let field = try #require(editor.selfAndDescendants(of: PlainTextField.self).first)
            library.renameSpace(space, to: "Studio")
            #expect(field.stringValue == "Studio")
            editor.close()
            #expect(library.space(space)?.name == "Studio")
            #expect(!controller.sidebarUndo.canUndo)

            // Emptied to type another, the field is left to it.
            editor = try open(space, in: controller)
            editor.debugType("")
            library.renameSpace(space, to: "Loft")
            #expect(editor.selfAndDescendants(of: PlainTextField.self).first?.stringValue == "")
            editor.close()
            #expect(library.space(space)?.name == "Loft" && !controller.sidebarUndo.canUndo)

            // After typing here too: the last name given is the one kept, and ⌘Z goes back to it.
            editor = try open(space, in: controller)
            editor.debugType("Den")
            library.renameSpace(space, to: "Attic")
            editor.debugType("Attic 2")
            editor.close()
            #expect(library.space(space)?.name == "Attic 2")
            controller.sidebarUndo.undo()
            #expect(library.space(space)?.name == "Attic")
        }
    }

    /// Esc doesn't take away a space just made once it's been named on another Mac or in another window (#1057).
    @Test func escKeepsANewSpaceNamedElsewhere() async throws {
        try await inWindow { controller, space in
            let library = Library.shared
            let names: [(typed: String?, given: String)] = [("Den", "Attic"), (nil, "Loft")]
            for name in names {
                let editor = try open(space, in: controller)
                var takenAway = false
                editor.onCancel = { takenAway = true }
                if let typed = name.typed { editor.debugType(typed) }
                library.renameSpace(space, to: name.given)
                editor.cancel()
                #expect(!takenAway && SpaceEditorPanel.current == nil)
                #expect(library.space(space)?.name == name.given)
            }
            // Untouched, it still goes.
            let editor = try open(space, in: controller)
            var takenAway = false
            editor.onCancel = { takenAway = true }
            editor.cancel()
            #expect(takenAway)
        }
    }

    /// The AI Apps space shows its own profile, which isn't one to change: on another, it would turn up among yours (#1057).
    @Test func theAIAppsSpaceStaysOnItsProfile() throws {
        let library = Library.shared
        let before = library.snapshot
        let theirs = library.headlessSpace().id
        let profile = try #require(library.directory.headless)
        defer {
            _ = library.removeProfile(profile.id)
            library.finishedRemovingProfile(profile.id)
            library.restore(before)
        }
        func menu(_ space: UUID) throws -> DropdownButton {
            try #require(SpaceEditorPanel(spaceID: space, controller: nil).selfAndDescendants(of: DropdownButton.self).first)
        }
        let locked = try menu(theirs)
        #expect(!locked.isEnabled && locked.options[locked.selectedIndex].title == profile.displayName)
        let yours = library.yourSpaces[0].id, open = try menu(yours)
        #expect(open.isEnabled && !open.options.contains { $0.title == profile.displayName })
        #expect(open.options[open.selectedIndex].title == library.directory.profile(library.profileID(ofSpace: yours))?.displayName)
    }

    /// What another window, a live folder or iCloud did while the editor was open stays (#1057).
    @Test func undoTakesBackOnlyWhatWasDoneInTheEditor() async throws {
        try await inWindow { controller, space in
            let library = Library.shared, old = try #require(library.space(space))
            let editor = try open(space, in: controller)
            let pin = try #require(library.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space)).id
            editor.debugDrag(0, to: ColorWheel.Spot(hue: 0.9, amount: 1))
            let arrived = library.addSpace(name: "Arrived").id
            editor.debugType("Play")
            let edited = try #require(library.space(space))
            #expect(edited.hue != old.hue && edited.name == "Play")
            editor.close()
            controller.sidebarUndo.undo()
            let back = try #require(library.space(space))
            #expect(back.name == "Work" && back.withDefaultColors(.slate) == back)
            #expect(library.bookmark(pin) != nil && library.space(arrived) != nil)
            controller.sidebarUndo.redo()
            #expect(library.space(space) == edited)
            #expect(library.bookmark(pin) != nil && library.space(arrived) != nil)
        }
    }

    /// A pinned split resized in another window meanwhile, which is only saved, keeps its new size (#1057).
    @Test func undoLeavesASplitResizedElsewhere() async throws {
        try await inWindow { controller, space in
            let library = Library.shared, old = try #require(library.space(space))
            let left = try #require(library.addBookmark(url: URL(string: "https://example.com/left")!, title: "Left", to: space)).id
            let right = try #require(library.addBookmark(url: URL(string: "https://example.com/right")!, title: "Right", to: space)).id
            var split = PinnedSplit(left: left, right: right)
            library.addPinnedSplits([split], in: space)
            let editor = try open(space, in: controller)
            editor.debugDrag(0, to: ColorWheel.Spot(hue: 0.9, amount: 1))
            split.layout.ratio = 0.7
            library.setPinnedSplitLayout(split)
            editor.close()
            controller.sidebarUndo.undo()
            #expect(library.space(space)?.hue == old.hue)
            #expect(library.pinnedSplits(in: space).map(\.layout.ratio) == [0.7])
        }
    }

    /// Deleted on another Mac or in another window while its editor is open: ⌘Z doesn't bring it back (#1057).
    @Test func aSpaceDeletedElsewhereStaysDeleted() async throws {
        // Whether the window or the editor hears of it first is up to chance.
        for _ in 0..<6 {
            try await inWindow { controller, space in
                let editor = try open(space, in: controller)
                editor.debugDrag(0, to: ColorWheel.Spot(hue: 0.9, amount: 1))
                Library.shared.removeSpace(space)
                try #require(Library.shared.space(space) == nil)
                #expect(SpaceEditorPanel.current == nil)
                #expect(!controller.sidebarUndo.canUndo)
            }
        }
    }

    /// Each part of a space goes back by itself, its icon, its picture and its profile too.
    @Test func eachEditIsTakenBackByItself() throws {
        let library = Library.shared
        let start = library.snapshot
        defer { library.restore(start) }
        let space = library.addSpace(name: "Work").id
        let before = library.snapshot
        library.setIcon("star", forSpace: space)
        library.setBackgroundImage("work.jpg", forSpace: space)
        let made = try #require(library.addProfile(forSpace: space)).id
        let after = library.snapshot
        library.restore(after.takingBack(.picture, of: space, to: before))
        #expect(library.space(space)?.backgroundImage == nil && library.space(space)?.icon == "star")
        #expect(library.profileID(ofSpace: space) == made)
        library.restore(after.takingBack(.profile, of: space, to: before))
        #expect(library.space(space)?.backgroundImage == "work.jpg" && library.profileID(ofSpace: space) != made)
        library.restore(after.takingBack([.icon, .picture, .profile], of: space, to: before))
        #expect(library.snapshot == before)
        #expect(library.removeProfile(made))
        library.finishedRemovingProfile(made)
    }
}

/// A space with a palette color is still readable by a Zigzag from before the palette, which knows only the older colors.
@MainActor struct SpaceColorCompatibilityTests {
    /// What 0.9.3 knew: its colors, and a space made of them.
    private enum OldColor: String, Decodable { case snow, graphite, ink, sky, sage, sand, rose, lavender, mint, peach }
    private struct OldSpace: Decodable { var name: String; var color: OldColor; var defaultColor: OldColor? }

    private func encoded(_ space: SpaceInfo) throws -> Data { try JSONEncoder().encode(space) }

    @Test func anOlderZigzagReadsAPaletteSpace() throws {
        let space = SpaceInfo(name: "Work", color: .slate, defaultColor: .slate).withDefaultColors(.slate)
        let old = try JSONDecoder().decode(OldSpace.self, from: encoded(space))
        #expect(old.name == "Work")
        #expect(old.color.rawValue == SpaceColor.slate.nearestLegacy.rawValue)
        #expect(old.defaultColor?.rawValue == SpaceColor.slate.nearestLegacy.rawValue)
        // Every palette color has an older one to stand in for it.
        for color in SpaceColor.palette {
            #expect(SpaceColor.legacyAll.contains(color.nearestLegacy))
            let data = try encoded(SpaceInfo(name: "S", color: color, defaultColor: color))
            #expect((try? JSONDecoder().decode(OldSpace.self, from: data)) != nil, "\(color)")
        }
    }

    @Test func aPaletteColorComesBack() throws {
        var space = SpaceInfo(name: "Work", color: .coral, defaultColor: .pine).withDefaultColors(.coral)
        space.icon = "star"
        space.defaultColor = .pine
        let back = try JSONDecoder().decode(SpaceInfo.self, from: encoded(space))
        #expect(back == space)
        #expect(back.color == .coral)
        #expect(back.defaultColor == .pine)
        #expect(back.dayDepth == 0.14 && back.nightDepth == 0.14 && back.tint == 1.4)
        #expect(back.clearTint == true && back.grain == 0.35)
        let stone = try JSONDecoder().decode(SpaceInfo.self, from: encoded(SpaceInfo(name: "S", color: .stone).withDefaultColors(.stone)))
        #expect(stone.texture == "linen" && stone.grain == 0.5)
    }

    @Test func anOlderColorIsWrittenAsBefore() throws {
        let space = SpaceInfo(name: "Home", color: .sage, defaultColor: .sage)
        let json = try #require(try JSONSerialization.jsonObject(with: encoded(space)) as? [String: Any])
        #expect(json["color"] as? String == "sage")
        #expect(json["paletteColor"] == nil)
        #expect(json["paletteDefaultColor"] == nil)
        #expect(try JSONDecoder().decode(SpaceInfo.self, from: encoded(space)) == space)
    }

    /// The beta that wrote "lagoon" into `color` reads as Slate, the color that took its place, keeping the look it
    /// has, and its next save is one an older Zigzag reads.
    @Test func aBetaFileWithAPaletteColorMigrates() throws {
        let id = UUID()
        let beta = #"{"id":"\#(id.uuidString)","name":"Personal","color":"lagoon","defaultColor":"lagoon","bookmarks":[],"hue":0.5,"intensity":0.8,"hue2":0.6,"intensity2":0.8,"angle":90,"translucency":0.45}"#
        let space = try JSONDecoder().decode(SpaceInfo.self, from: Data(beta.utf8))
        #expect(space.id == id)
        #expect(space.color == .slate)
        #expect(space.defaultColor == .slate)
        #expect(space.hue == 0.5 && space.hue2 == 0.6 && space.translucency == 0.45)
        let old = try JSONDecoder().decode(OldSpace.self, from: encoded(space))
        #expect(old.color.rawValue == SpaceColor.slate.nearestLegacy.rawValue)
        #expect(try JSONDecoder().decode(SpaceInfo.self, from: encoded(space)) == space)
    }

    /// A color from a newer Zigzag doesn't make the space, and the whole library with it, unreadable.
    @Test func anUnknownColorReadsAsGraphite() throws {
        let json = #"{"id":"\#(UUID().uuidString)","name":"Later","color":"aurora","bookmarks":[]}"#
        #expect(try JSONDecoder().decode(SpaceInfo.self, from: Data(json.utf8)).color == .graphite)
    }
}

/// With TEST_RUNNER_ZIGZAG_EDITOR_SHOTS set to a folder: pictures of the space editor for a plain color, a gradient
/// and a see-through space, light and dark.
@MainActor
struct SpaceEditorShotsTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZIGZAG_EDITOR_SHOTS"] != nil)) func picturesOfTheEditor() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ZIGZAG_EDITOR_SHOTS"]!)
        let prefix = ProcessInfo.processInfo.environment["ZIGZAG_EDITOR_SHOTS_PREFIX"] ?? "space-editor"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let id = Library.shared.spaces[0].id
        let cases: [(String, (inout SpaceInfo) -> Void)] = [
            ("plain", { $0.hue = 0.62; $0.brightness = 0.3; $0.hue2 = nil; $0.translucency = nil; $0.grain = nil; $0.clearTint = nil }),
            ("gradient", { $0.hue = 0.62; $0.brightness = 0.3; $0.hue2 = 0.75; $0.brightness2 = 0.45; $0.angle = 90; $0.translucency = nil; $0.grain = nil; $0.clearTint = nil }),
            ("see-through", { $0.hue = 0.62; $0.brightness = 0.93; $0.hue2 = nil; $0.translucency = 1; $0.clearGlass = nil; $0.grain = 0.3; $0.clearTint = nil }),
        ]
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (name, change) in cases {
                var space = try #require(Library.shared.space(id))
                space.name = "Work"
                change(&space)
                Library.shared.setLook(space)
                Library.shared.renameSpace(id, to: "Work")
                let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 420, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                defer { window.close() }
                let host = ColorView(color: Tokens.Color.dynamic(light: NSColor(white: 0.93, alpha: 1), dark: NSColor(white: 0.16, alpha: 1)))
                host.frame = NSRect(x: 0, y: 0, width: 420, height: 900)
                window.contentView = host
                let anchor = NSView(frame: NSRect(x: 360, y: 860, width: 20, height: 20))
                host.addSubview(anchor)
                let editor = SpaceEditorPanel(spaceID: id, controller: nil)
                editor.show(in: host, below: anchor)
                editor.alphaValue = 1
                host.layoutSubtreeIfNeeded()
                editor.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                let rect = editor.frame.insetBy(dx: -16, dy: -16).intersection(host.bounds)
                if let rep = host.bitmapImageRepForCachingDisplay(in: rect) {
                    host.cacheDisplay(in: rect, to: rep)
                    try rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(prefix)-\(name)-\(look).png"))
                }
                editor.close()
            }
        }
    }
}
