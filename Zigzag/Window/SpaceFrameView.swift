import AppKit

/// The window's frame, behind everything: the space's color, its gradient, its grain, and the frosted desktop for a
/// see-through space. A browser window draws it behind its sidebar and page, Zigzag Mini behind its page, so the
/// two are the same space's color down to the grain.
class SpaceFrameView: ColorView {
    /// Paints the window for a space: its mode, color, gradient, how see-through it is, and grain. Private windows are
    /// always dark graphite, with no effects. Returns the color and gradient end it used, for what floats on it.
    @discardableResult
    func paint(_ space: SpaceInfo, isPrivate: Bool, animated: Bool, crossFadesMode: Bool = true) -> (color: NSColor, end: NSColor?) {
        if !isPrivate {
            let mode = space.readableAppearance
            let name: NSAppearance.Name? = mode == "light" ? .aqua : mode == "dark" ? .darkAqua : nil
            if window?.appearance?.name != name {
                // Light to dark and back cross-fades with the color, rather than snapping.
                if animated, crossFadesMode, !Tokens.Motion.reduceMotion, let frameLayer = window?.contentView?.superview?.layer {
                    let fade = CATransition()
                    fade.type = .fade
                    fade.duration = Tokens.Motion.large
                    fade.timingFunction = Tokens.Motion.easeOut
                    frameLayer.add(fade, forKey: "appearance")
                }
                window?.appearance = name.flatMap(NSAppearance.init(named:))
            }
        }
        let (color, end, clear) = Self.frameColors(of: space, isPrivate: isPrivate)
        // See-through: the frosted desktop shows through, and the space's color washes over it, thinner the more shows.
        // Only clear glass needs a see-through window, which macOS shows at 80 Hz on a 120 Hz display (#394).
        let (seeThroughWindow, liquid) = Self.glassKind(clear: clear, space)
        glassTurn += 1
        // Off the glass onto a solid color (the end of a swipe or switch from a see-through space): the wash over the
        // glass turns to the solid color first, and only then does the glass go, under it, unseen.
        if animated, !clear, glassWanted, !Tokens.Motion.reduceMotion {
            let turn = glassTurn
            setColor(color, animated: false)
            setGradient(from: color, to: end ?? color, angle: space.gradientAngle, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.large + 0.05) { [weak self] in
                guard let self, self.glassTurn == turn else { return }
                self.window?.isOpaque = !seeThroughWindow
                self.window?.backgroundColor = seeThroughWindow ? NSWindow.seeThroughBackground : .windowBackgroundColor
                self.setGlass(false)
                self.setGradient(from: color, to: end, angle: space.gradientAngle, animated: false)
            }
        } else {
            window?.isOpaque = !seeThroughWindow
            window?.backgroundColor = seeThroughWindow ? NSWindow.seeThroughBackground : .windowBackgroundColor
            setGlass(clear, clear: liquid, tint: space.frameColor)
            setGlassLook(nil)
            // See-through, the wash goes in the gradient layer, the one above the frosted desktop (the frame's own
            // color sits under it and would be hidden); a single color washes as a gradient of itself.
            setFrameColor(clear ? .clear : color, animated: animated)
            setGradient(from: color, to: clear ? end ?? color : end, angle: space.gradientAngle, animated: animated)
        }
        setGrain(isPrivate ? 0 : space.grain ?? 0, texture: space.texture, animated: animated)
        return (color, end)
    }

    /// What a space lays on the frame: its color, where its gradient ends, and whether the desktop shows through.
    static func frameColors(of space: SpaceInfo, isPrivate: Bool) -> (color: NSColor, end: NSColor?, clear: Bool) {
        // Reduce Transparency in System Settings: a see-through space shows its color solid instead.
        let clear = !isPrivate && space.isSeeThrough && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        // Solid, the space's own color at full strength; see-through, thinned over the frosting.
        let reduced = space.isSeeThrough && !clear
        let color = isPrivate ? SpaceColor.graphite.background : reduced ? space.background : space.frameColor
        let end = isPrivate ? nil : reduced ? space.background2 : space.frameColor2
        return (color, end, clear)
    }

    /// The frame's own color, faded to from the one on screen when `animated`: a swipe called off or a switch goes
    /// there from wherever the fingers left it. (`setColor` takes the new color at once, so it has nothing to fade.)
    private func setFrameColor(_ color: NSColor, animated: Bool) {
        let shown = layer?.presentation()?.backgroundColor ?? layer?.backgroundColor
        setColor(color, animated: false)
        guard animated, let layer, let shown, let now = layer.backgroundColor, !CALayer.sameColor(shown, now) else { return }
        let fade = CABasicAnimation(keyPath: "backgroundColor")
        fade.fromValue = shown
        fade.toValue = now
        fade.duration = Tokens.Motion.large
        fade.timingFunction = Tokens.Motion.easeOut
        layer.add(fade, forKey: "backgroundColor")
    }

    /// The glass's own light or dark, nil to follow the window's.
    private func setGlassLook(_ look: NSAppearance?) {
        for glass in [glassView, clearGlass].compactMap({ $0 }) where glass.appearance !== look { glass.appearance = look }
    }

    /// Counts paints, so a glass waiting to go after a wash leaves a newer paint alone.
    private var glassTurn = 0

    /// Partway through a swipe: `space`'s color, gradient and grain `share` of the way to `next`'s, following the
    /// fingers. The mode stays `space`'s until the switch lands, so nothing restyles mid-swipe.
    @discardableResult
    func paint(_ space: SpaceInfo, toward next: SpaceInfo, share: CGFloat) -> (color: NSColor, end: NSColor?) {
        // Each space's colors as its own window shows them, light or dark, so the blend runs from one to the other.
        let a = Self.ownFrameColors(of: space), b = Self.ownFrameColors(of: next)
        let color = SpaceInfo.mix(a.color, b.color, by: share)
        let end = a.end == nil && b.end == nil ? nil : SpaceInfo.mix(a.end ?? a.color, b.end ?? b.color, by: share)
        // A fade still running from the last switch would hold its color over this one.
        layer?.removeAnimation(forKey: "backgroundColor")
        gradientLayer.removeAllAnimations()
        grainLayer.removeAllAnimations()
        // Either one see-through: the glass is under the whole blend and the color washes over it, so a solid space's
        // color thins into the other's glass (or thickens out of it) with the fingers, never a glass block beside it.
        let glassy = a.clear || b.clear
        glassTurn += 1
        if glassy {
            let kind = Self.glassKind(clear: true, a.clear ? space : next)
            if kind.seeThrough, window?.isOpaque == true {
                window?.isOpaque = false
                window?.backgroundColor = NSWindow.seeThroughBackground
            }
            let tint = SpaceInfo.mix(space.inOwnLook(space.frameColor), next.inOwnLook(next.frameColor), by: share)
            // Already under the window as this kind: only the tint it reports moves with the fingers, cheaply.
            if glassWanted, glassLiquid == kind.liquid {
                let liquid = kind.liquid && SpaceInfo.hasClearGlass
                windowGlass = WindowGlass(isClear: liquid, tint: liquid ? tint : nil)
            } else {
                setGlass(true, clear: kind.liquid, tint: tint)
            }
            // The glass is the see-through space's, in its own light or dark from the first move: under a solid
            // space's color it's covered then, so it never changes as the swipe lands (#649).
            let owner = a.clear && (!b.clear || share < 0.5) ? space : next
            setGlassLook(owner.windowAppearance)
        } else if glassWanted {
            // Glass left from a wash that hadn't gone yet: two solid colors cover it all.
            window?.isOpaque = true
            window?.backgroundColor = .windowBackgroundColor
            setGlass(false)
        }
        setColor(glassy ? .clear : color, animated: false)
        let t = Double(min(max(share, 0), 1))
        // Nothing switches at a point the fingers can hover over: the gradient turns from one angle to the other (a
        // space with no gradient has no angle to keep), and the grain keeps the texture of the space that has grain.
        let angle = a.end == nil ? next.gradientAngle : b.end == nil ? space.gradientAngle
            : Self.turn(from: space.gradientAngle, to: next.gradientAngle, by: t)
        setGradient(from: color, to: glassy ? end ?? color : end, angle: angle, animated: false)
        let grainA = space.grain ?? 0, grainB = next.grain ?? 0
        let texture = grainA <= 0 ? next.texture : grainB <= 0 ? space.texture : t < 0.5 ? space.texture : next.texture
        setGrain(grainA * (1 - t) + grainB * t, texture: texture, animated: false)
        return (color, end)
    }

    /// The angle `share` of the way from `from` to `to`, the short way round, in degrees.
    static func turn(from: Double, to: Double, by share: Double) -> Double {
        var delta = (to - from).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
        return from + delta * share
    }

    /// `frameColors`, fixed as the space's own window resolves them.
    private static func ownFrameColors(of space: SpaceInfo) -> (color: NSColor, end: NSColor?, clear: Bool) {
        let colors = frameColors(of: space, isPrivate: false)
        return (space.inOwnLook(colors.color), colors.end.map(space.inOwnLook), colors.clear)
    }

    // MARK: Glass

    /// Whether the window is see-through and the glass is Liquid Glass, for a space that shows the desktop (`clear`).
    private static func glassKind(clear: Bool, _ space: SpaceInfo) -> (seeThrough: Bool, liquid: Bool) {
        let shipped = (seeThrough: clear && space.usesClearGlass, liquid: space.usesClearGlass)
        #if DEBUG
        return shipped.seeThrough ? GlassVariant.now.window : shipped
        #else
        return shipped
        #endif
    }

    /// Frosted glass behind the frame, for spaces that want the desktop to show through: blurred, so what's behind
    /// reads as soft shapes and never as text under the sidebar's own. The sidebar's material, the clearest there is.
    private lazy var glassView: NSVisualEffectView = {
        let glass = NSVisualEffectView()
        glass.blendingMode = .behindWindow
        glass.material = .sidebar
        // Live while the window is in front; a still frosting behind other apps' windows, as macOS's own sidebars.
        glass.state = .followsWindowActiveState
        glass.isHidden = true
        addSubview(glass, positioned: .below, relativeTo: nil)
        glass.wantsLayer = true
        glass.layer?.zPosition = -3
        return glass
    }()

    /// The frosting always covers all of what's behind: anything thinner lets it through sharp, and its text then
    /// reads under the sidebar's own. See-through spaces thin their color over the blur instead.
    /// `clear`: Liquid Glass, really transparent and still blurred. The frame's wash, drawn over it, carries the color;
    /// `tint` is only what the floating sidebar's glass matches. Before macOS 26 the frosted glass stands in.
    func setGlass(_ on: Bool, clear: Bool = false, tint: NSColor? = nil) {
        #if DEBUG
        let on = on && GlassVariant.now != .noGlass && GlassVariant.now != .seeThroughNoGlass
        #endif
        glassWanted = on
        glassLiquid = clear
        let liquid = clear && SpaceInfo.hasClearGlass
        windowGlass = on ? WindowGlass(isClear: liquid, tint: liquid ? tint : nil) : nil
        defer { refreshGlassOcclusion() }
        if #available(macOS 26.0, *), clear {
            glassView.isHidden = true
            let glass = clearGlass as? NSGlassEffectView ?? makeClearGlass()
            glass.isHidden = !on
            // Untinted: the wash over it is the space's color, and a tint here laid the color on twice.
            glass.tintColor = nil
            if on { place(glass) }
            // The glass draws over the frame's own grain, so it carries its own, kept in step by `setGrain`.
            if glass.contentView == nil {
                let content = NSView()
                content.wantsLayer = true
                content.layer?.addSublayer(glassGrain)
                glass.contentView = content
            }
            Tokens.Motion.withoutAnimation { glassGrain.frame = glassGrainBounds }
            return
        }
        clearGlass?.isHidden = true
        glassView.isHidden = !on
        glassView.material = .sidebar
        #if DEBUG
        if let material = GlassVariant.now.material { glassView.material = material }
        #endif
        if on { place(glassView) }
    }

    /// Puts a glass where it needs to be, its corners rounded as the window's: glass is drawn by the window server
    /// behind the window, which doesn't round it, so a square corner would show past the window's (#649).
    private func place(_ glass: NSView) {
        glass.frame = glassFrame
        let radius = window.map { PageCardView.attachedRadius(in: $0) } ?? 0
        if #available(macOS 26.0, *), let liquid = glass as? NSGlassEffectView {
            if liquid.cornerRadius != radius { liquid.cornerRadius = radius }
        } else if let frosted = glass as? NSVisualEffectView, glassRadius != radius {
            glassRadius = radius
            frosted.maskImage = radius > 0 ? Self.roundedMask(radius: radius) : nil
        }
    }
    private var glassRadius: CGFloat = 0

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    @available(macOS 26.0, *)
    private func makeClearGlass() -> NSGlassEffectView {
        let made = NSGlassEffectView()
        // Regular, not the clear style: the clear style hardly blurs, so other windows' text read sharp under
        // the sidebar's own. Regular keeps a real blur; how much color covers it is the wash's job.
        made.style = .regular
        made.cornerRadius = 0
        made.wantsLayer = true
        made.layer?.zPosition = -3
        addSubview(made, positioned: .below, relativeTo: nil)
        clearGlass = made
        return made
    }

    /// Makes the glass a see-through `space` would use, out of sight, so a swipe to it doesn't make it on its first move.
    func prepareGlass(for space: SpaceInfo) {
        let (_, _, clear) = Self.frameColors(of: space, isPrivate: false)
        guard clear, Self.glassKind(clear: true, space).liquid else { return }
        if #available(macOS 26.0, *), clearGlass == nil {
            let made = makeClearGlass()
            made.isHidden = true
        }
    }

    /// The glass the window shows through now, nil while it's solid: what the floating sidebar's glass matches.
    private(set) var windowGlass: WindowGlass?

    /// Where the glass needs to be: only what you can see through. The whole frame, unless something opaque covers
    /// part of it for good.
    var glassFrame: NSRect { bounds }
    private var glassGrainBounds: NSRect { NSRect(origin: .zero, size: glassFrame.size) }

    /// Nothing to see through right now, so the glass rests.
    var glassIsCovered: Bool { false }

    /// Puts the glass where it needs to be now (after what covers it changes).
    func refreshGlassFrame() {
        if !glassView.isHidden { place(glassView) }
        if let clearGlass, !clearGlass.isHidden {
            place(clearGlass)
            Tokens.Motion.withoutAnimation { glassGrain.frame = glassGrainBounds }
        }
    }

    /// The kind of glass last asked for: Liquid Glass (`clear`) or the frosting.
    private var glassLiquid = false
    /// Whether the space wants glass; `refreshGlassOcclusion` keeps it off while the window can't be seen.
    private var glassWanted = false
    /// Follows the window's visibility for as long as the view is in one, so the glass comes back the moment the
    /// window shows (at launch, from behind another window, back from the Dock).
    private var occlusionObserver: NSObjectProtocol?
    /// Follows the screen locking, which hides every window without anyone moving it.
    private var lockObserver: NSObjectProtocol?
    /// Locked since the window was last seen: the glass stays as it was, so unlocking shows the window at once
    /// rather than without its glass until macOS says it's in sight (black behind it in full screen).
    private var keptThroughLock = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        [occlusionObserver, lockObserver].compactMap { $0 }.forEach(NotificationCenter.default.removeObserver)
        occlusionObserver = nil
        lockObserver = nil
        guard let window else { return }
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.refreshGlassOcclusion() } }
        occlusionObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main, using: refresh)
        lockObserver = NotificationCenter.default.addObserver(forName: ScreenLock.changedNotification, object: nil, queue: .main, using: refresh)
        refreshGlassOcclusion()
    }

    isolated deinit {
        [occlusionObserver, lockObserver].compactMap { $0 }.forEach(NotificationCenter.default.removeObserver)
    }

    /// A window you can't see (behind others, minimized, on another desktop) needs no live blur: the glass goes
    /// until it shows again, so the window server isn't re-blurring a window nobody is looking at. A locked screen
    /// isn't that: the glass stays for the unlock.
    func refreshGlassOcclusion() {
        let visible = window?.occlusionState.contains(.visible) ?? true
        if ScreenLock.shared.isLocked { keptThroughLock = true } else if visible { keptThroughLock = false }
        let on = glassWanted && (visible || keptThroughLock) && !glassIsCovered
        if let clearGlass, !clearGlass.isHidden || on { clearGlass.alphaValue = on ? 1 : 0 }
        glassView.alphaValue = on ? 1 : 0
    }

    #if DEBUG
    /// The frame's own color and the wash over it as drawn now: the base color, the wash's colors and its opacity.
    var debugDrawnWash: (base: CGColor?, wash: [CGColor], opacity: Float) {
        let base = (layer?.presentation() ?? layer)?.backgroundColor
        let gradient = gradientLayer.presentation() ?? gradientLayer
        return (base, (gradient.colors as? [CGColor]) ?? [], gradient.opacity)
    }

    var debugGlass: [String: Any] {
        ["opaque": window?.isOpaque ?? false, "wanted": glassWanted, "frosted": !glassView.isHidden, "frostedAlpha": glassView.alphaValue,
         "clear": clearGlass.map { !$0.isHidden } ?? false, "clearAlpha": clearGlass?.alphaValue ?? -1,
         "clearFrame": NSStringFromRect(clearGlass?.frame ?? .zero), "frostedFrame": NSStringFromRect(glassView.frame), "occlusionVisible": window?.occlusionState.contains(.visible) ?? false,
         "background": window?.backgroundColor.description ?? "", "radius": glassCornerRadius]
    }

    /// How round the shown glass's corners are.
    private var glassCornerRadius: CGFloat {
        if #available(macOS 26.0, *), let liquid = clearGlass as? NSGlassEffectView, !liquid.isHidden { return liquid.cornerRadius }
        return glassView.isHidden ? -1 : glassRadius
    }

    /// The Liquid Glass shown now: whether it's the blurring regular style and whether it carries a tint; nil while there's none.
    var debugLiquidGlass: (regularStyle: Bool, tinted: Bool)? {
        guard #available(macOS 26.0, *), let glass = clearGlass as? NSGlassEffectView, !glass.isHidden else { return nil }
        return (glass.style == .regular, glass.tintColor != nil)
    }

    /// The colors of the wash over the glass, as drawn now.
    var debugWash: [CGColor] { gradientLayer.opacity > 0 ? (gradientLayer.colors as? [CGColor]) ?? [] : [] }
    #endif

    /// The clear glass, once a clear space has asked for it.
    private var clearGlass: NSView?
    /// Grain inside the clear glass, matching the frame's.
    private lazy var glassGrain: CALayer = {
        let grain = CALayer()
        grain.backgroundColor = MaterialImages.grain.cgColor
        grain.opacity = 0
        return grain
    }()

    // MARK: Gradient and grain

    /// A second color the frame fades into, corner to corner, under the grain.
    private lazy var gradientLayer: CAGradientLayer = {
        let gradient = CAGradientLayer()
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        gradient.zPosition = -2
        gradient.opacity = 0
        layer?.insertSublayer(gradient, at: 0)
        return gradient
    }()
    private var gradientColors: (NSColor, NSColor)?

    func setGradient(from start: NSColor, to end: NSColor?, angle: Double = 45, animated: Bool) {
        gradientColors = end.map { (start, $0) }
        // The angle as two points on the unit square, through its middle (0° runs left to right, 90° top to bottom;
        // the view is flipped, so y grows downward here too).
        let r = angle * .pi / 180
        let dx = cos(r) / 2, dy = sin(r) / 2
        Tokens.Motion.withoutAnimation {
            gradientLayer.startPoint = CGPoint(x: 0.5 - dx, y: 0.5 - dy)
            gradientLayer.endPoint = CGPoint(x: 0.5 + dx, y: 0.5 + dy)
        }
        applyGradient(animated: animated)
    }

    private func applyGradient(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Tokens.Motion.large)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
        if let (start, end) = gradientColors {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let colors = [start.cgColor, end.cgColor]
                // The same colors again would fade the whole window from them to them.
                let shown = (gradientLayer.colors as? [CGColor]) ?? []
                if shown.count != 2 || !zip(shown, colors).allSatisfy({ CALayer.sameColor($0, $1) }) { gradientLayer.colors = colors }
            }
            if gradientLayer.opacity != 1 { gradientLayer.opacity = 1 }
        } else if gradientLayer.opacity != 0 {
            gradientLayer.opacity = 0
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyGradient(animated: false)
    }

    /// The frame's grain, under everything else: the same fine noise as Zigzag's own branded screens.
    private lazy var grainLayer: CALayer = {
        let grain = CALayer()
        grain.backgroundColor = MaterialImages.grain.cgColor
        grain.opacity = 0
        grain.zPosition = -1
        layer?.insertSublayer(grain, at: 0)
        return grain
    }()

    /// The grain's texture now (`SpaceInfo.texture`).
    private var grainTexture: String?

    /// 0 is smooth; 1 is as much as reads as texture without becoming noise.
    func setGrain(_ amount: Double, texture: String? = nil, animated: Bool) {
        #if DEBUG
        let amount = GlassVariant.now.dropsGrain ? 0 : amount
        #endif
        let target = Float(min(max(amount, 0), 1) * 0.18)
        if texture != grainTexture {
            grainTexture = texture
            Tokens.Motion.withoutAnimation {
                grainLayer.backgroundColor = MaterialImages.texture(texture).cgColor
                glassGrain.backgroundColor = MaterialImages.texture(texture).cgColor
            }
        }
        guard grainLayer.opacity != target || glassGrain.opacity != target else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Tokens.Motion.large)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
        grainLayer.opacity = target
        glassGrain.opacity = target
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation { grainLayer.frame = bounds; gradientLayer.frame = bounds }
        refreshGlassFrame()
    }
}

/// The glass a see-through window shows the desktop through: Liquid Glass tinted with the space's color, or the
/// frosting (no tint: the color washes over it).
struct WindowGlass: Equatable {
    var isClear: Bool
    var tint: NSColor?
}

#if DEBUG
/// Debug only: other ways to build a clear glass window, to compare frame rates on a 120 Hz display (#394). Set with
/// `-ZZGlassVariant <name>` at launch, `glassvariant <name>` or Debug › Glass Variant; never saved.
enum GlassVariant: String, CaseIterable {
    /// As shipped.
    case current
    /// No grain in the frame, the clear glass or the sidebar.
    case noGrain
    /// No shadows under the page cards.
    case noCardShadow
    case noGrainNoShadow
    /// See-through window and Liquid Glass as shipped, with an opaque layer under each page card.
    case opaqueUnderPage
    /// Opaque window, Liquid Glass kept.
    case opaqueGlass
    /// See-through window, frosted glass instead of Liquid Glass.
    case frostedSeeThrough
    /// Opaque window, `NSVisualEffectView` behind the window (`-ZZGlassMaterial`, under-window background by default).
    case visualEffect
    /// Opaque window, no glass: the space's color solid.
    case noGlass
    /// See-through window, no glass: the desktop shows through sharp.
    case seeThroughNoGlass

    static var now: GlassVariant = {
        let args = ProcessInfo.processInfo.arguments
        let name = args.firstIndex(of: "-ZZGlassVariant").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        return name.flatMap(GlassVariant.init(rawValue:)) ?? .current
    }()

    /// For a clear glass space: whether the window stays see-through, and whether the glass is Liquid Glass.
    var window: (seeThrough: Bool, liquid: Bool) {
        switch self {
        case .opaqueGlass: (false, true)
        case .frostedSeeThrough: (true, false)
        case .visualEffect, .noGlass: (false, false)
        case .seeThroughNoGlass: (true, true)
        default: (true, true)
        }
    }

    var dropsGrain: Bool { self == .noGrain || self == .noGrainNoShadow }
    var dropsCardShadow: Bool { self == .noCardShadow || self == .noGrainNoShadow }
    var backsPageOpaque: Bool { self == .opaqueUnderPage }

    /// The frosting's material, when this variant picks one.
    var material: NSVisualEffectView.Material? {
        guard self == .visualEffect else { return nil }
        let args = ProcessInfo.processInfo.arguments
        let name = args.firstIndex(of: "-ZZGlassMaterial").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        let materials: [String: NSVisualEffectView.Material] = [
            "sidebar": .sidebar, "underWindowBackground": .underWindowBackground, "hudWindow": .hudWindow, "fullScreenUI": .fullScreenUI,
            "headerView": .headerView, "windowBackground": .windowBackground, "menu": .menu, "popover": .popover, "titlebar": .titlebar,
            "contentBackground": .contentBackground, "sheet": .sheet, "toolTip": .toolTip, "underPageBackground": .underPageBackground,
        ]
        return name.flatMap { materials[$0] } ?? .underWindowBackground
    }
}

/// What keeps the window server drawing a window that sits still (`idle audit`, and the tests' guard).
@MainActor
enum IdleWork {
    static func isEndless(_ animation: CAAnimation) -> Bool {
        animation.repeatCount == .infinity || animation.repeatDuration == .infinity || animation.repeatCount > 10_000
    }

    /// Every animation in the window, hidden layers and effect views' own layers included, that never ends or runs
    /// longer than `seconds` from now, as "path key repeat duration", with "hidden" when it doesn't show.
    static func animations(in window: NSWindow, longerThan seconds: CFTimeInterval = 0) -> [String] {
        guard let top = window.contentView?.superview?.layer ?? window.contentView?.layer else { return [] }
        var found: [String] = []
        let now = CACurrentMediaTime()
        func walk(_ layer: CALayer, path: String, hidden: Bool) {
            let hidden = hidden || layer.isHidden || layer.opacity <= 0
            let here = path + "/" + (layer.delegate.map { "\(type(of: $0))" } ?? "\(type(of: layer))")
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key) else { continue }
                let start = animation.beginTime > 0 ? layer.convertTime(animation.beginTime, to: nil) : now
                let left = start + animation.duration * Double(max(animation.repeatCount, 1)) - now
                guard isEndless(animation) || left > seconds else { continue }
                found.append("\(here) \(key) repeat \(animation.repeatCount) duration \(animation.duration)\(hidden ? " hidden" : "")")
            }
            (layer.sublayers ?? []).forEach { walk($0, path: here, hidden: hidden) }
        }
        walk(top, path: "", hidden: false)
        return found
    }

    /// Layers asking for HDR or float compositing, which an HDR display then composites the whole window in.
    static func extendedRangeLayers(in window: NSWindow) -> [String] {
        guard let top = window.contentView?.superview?.layer ?? window.contentView?.layer else { return [] }
        var found: [String] = []
        func walk(_ layer: CALayer) {
            if layer.wantsExtendedDynamicRangeContent || layer.contentsFormat == .RGBA16Float || layer is CAMetalLayer {
                found.append(layer.delegate.map { "\(type(of: $0))" } ?? "\(type(of: layer))")
            }
            (layer.sublayers ?? []).forEach(walk)
        }
        walk(top)
        return found
    }

    /// Shown blurs of what's behind the window (and Liquid Glass), as "class size".
    static func liveBlurs(in window: NSWindow) -> [String] {
        guard let top = window.contentView?.superview ?? window.contentView else { return [] }
        var found: [String] = []
        func walk(_ view: NSView) {
            guard !view.isHidden, view.alphaValue > 0 else { return }
            let size = "\(Int(view.frame.width))x\(Int(view.frame.height))"
            if let effect = view as? NSVisualEffectView, effect.blendingMode == .behindWindow { found.append("\(type(of: view)) \(size)") }
            if #available(macOS 26.0, *), view is NSGlassEffectView { found.append("\(type(of: view)) \(size)") }
            view.subviews.forEach(walk)
        }
        walk(top)
        return found
    }
}
#endif
