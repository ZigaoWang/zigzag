import AppKit

/// The window's frame, behind everything: the space's color, its gradient, its grain, and the frosted desktop for a
/// see-through space. A browser window draws it behind its sidebar and page, Zigzag Mini behind its page, so the
/// two are the same space's color down to the grain.
class SpaceFrameView: ColorView {
    /// Paints the window for a space: its mode, color, gradient, how see-through it is, and grain. Private windows are
    /// always dark graphite, with no effects. Returns the color and gradient end it used, for what floats on it.
    @discardableResult
    func paint(_ space: SpaceInfo, isPrivate: Bool, animated: Bool, crossFadesMode: Bool = true) -> (color: NSColor, end: NSColor?) {
        // The glass's light or dark as it shows now, before the window takes the space's.
        let shownLook = shownGlassLook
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
        // A swipe's landing already carries the look here on the lists' clock: only where it ends is set.
        let landed = isLanding(to: space.id)
        let animated = animated && !landed
        if !landed { endLanding() }
        glassTurn += 1
        // Off the glass onto a solid color (the end of a swipe or switch from a see-through space): the wash over the
        // glass turns to the solid color first, and only then does the glass go, under it, unseen.
        if animated || landed, !clear, glassWanted, !Tokens.Motion.reduceMotion {
            let turn = glassTurn
            let wait = max(Tokens.Motion.large, (landing?.until ?? 0) - CACurrentMediaTime())
            // The glass keeps the light or dark it shows (the window's may have just changed) until it goes.
            glassFollowsWindow = false
            setColor(color, animated: false)
            setGradient(from: color, to: end ?? color, angle: space.gradientAngle, animated: animated)
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.05) { [weak self] in
                guard let self, self.glassTurn == turn else { return }
                self.window?.isOpaque = !seeThroughWindow
                self.window?.backgroundColor = seeThroughWindow ? NSWindow.seeThroughBackground : .windowBackgroundColor
                self.setGlass(false)
                self.endBlend()
                self.restGlassLook()
                self.setGradient(from: color, to: end, angle: space.gradientAngle, animated: false)
            }
        } else {
            window?.isOpaque = !seeThroughWindow
            window?.backgroundColor = seeThroughWindow ? NSWindow.seeThroughBackground : .windowBackgroundColor
            let kindBefore = glassWanted ? glassLiquid : nil
            let glassShownBefore = shownGlass != nil
            setGlass(clear, clear: liquid, tint: space.frameColor)
            // Landing, the glass is already on its way to where it rests, and stays there.
            if landed, clear { glassFollowsWindow = true } else {
                settleGlassLook(wasShown: glassShownBefore, before: shownLook, kindBefore: kindBefore, animated: animated && clear)
            }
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

    /// The glass in the window's light or dark again.
    private func restGlassLook() { setGlassLook(nil) }

    /// The glass's own light or dark, nil to follow the window's.
    private func setGlassLook(_ look: NSAppearance?) {
        glassFollowsWindow = look == nil
        showGlass(darkness: Self.darkness(look ?? window?.appearance))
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
        endLanding()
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
            // space's color it's covered then, so it never changes as the swipe lands (#649). Two see-through spaces
            // in different light and dark: the coming one's glass fades in over the other's with the fingers, so the
            // glass never turns at once at some point of the swipe.
            let from = a.clear ? space.windowAppearance : next.windowAppearance
            let to = b.clear ? next.windowAppearance : space.windowAppearance
            if Self.look(from) != Self.look(to) {
                blendTurn += 1
                glassFollowsWindow = false
                showGlass(darkness: Self.darkness(from) * (1 - share) + Self.darkness(to) * share)
            } else {
                endBlend()
                setGlassLook(from)
            }
        } else if glassWanted {
            // Glass left from a wash that hadn't gone yet: two solid colors cover it all.
            window?.isOpaque = true
            window?.backgroundColor = .windowBackgroundColor
            setGlass(false)
            endBlend()
        } else {
            endBlend()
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

    // MARK: Landing a swipe

    /// A swipe's landing look running on the render server: the space it lands on and when it's done.
    private var landing: (space: UUID, until: CFTimeInterval)?

    private func isLanding(to space: UUID) -> Bool {
        guard let landing, landing.space == space else { return false }
        return CACurrentMediaTime() < landing.until
    }

    private static let landingKey = "swipeLanding"

    /// The fingers lifted: the rest of the way from `share` to `next`'s look, on the render server along the lists' own
    /// settle (`progress`, from `began`), so the color keeps moving while the switch's work holds the main thread (#649).
    /// Returns each sample's share and colors, for what floats on the frame.
    @discardableResult
    func landPaint(_ space: SpaceInfo, toward next: SpaceInfo, from share: CGFloat, began: CFTimeInterval, duration: TimeInterval,
                   progress: (TimeInterval) -> CGFloat) -> [(share: CGFloat, color: NSColor, end: NSColor?)] {
        guard duration > 0, !Tokens.Motion.reduceMotion, let layer else { return [] }
        let a = Self.ownFrameColors(of: space), b = Self.ownFrameColors(of: next)
        let glassy = a.clear || b.clear
        // Sampled every few milliseconds, each share drawn as the fingers would have drawn it.
        let count = max(2, Int(duration * 120))
        let shares = (0...count).map { i in share + (1 - share) * min(max(progress(duration * Double(i) / Double(count)), 0), 1) }
        let looks = shares.map { Self.mixed(space, a, toward: next, b, share: $0) }
        let darkFrom = Self.darkness(a.clear ? space.windowAppearance : next.windowAppearance)
        let darkTo = Self.darkness(b.clear ? next.windowAppearance : space.windowAppearance)
        var bases: [CGColor] = [], washes: [[CGColor]] = [], starts: [CGPoint] = [], ends: [CGPoint] = []
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for look in looks {
                bases.append((glassy ? NSColor.clear : look.color).cgColor)
                washes.append([look.color.cgColor, (look.end ?? look.color).cgColor])
                let (start, end) = Self.points(angle: look.angle)
                starts.append(start)
                ends.append(end)
            }
        }
        let grains = looks.map { Float(min(max($0.grain, 0), 1) * 0.18) }
        let begin = layer.convertTime(began, from: nil)
        func keyframes(_ path: String, _ values: [Any], on target: CALayer?) {
            guard let target else { return }
            let frames = CAKeyframeAnimation(keyPath: path)
            frames.values = values
            frames.calculationMode = .linear
            frames.duration = duration
            frames.beginTime = begin
            frames.fillMode = .backwards
            target.add(frames, forKey: Self.landingKey + path)
        }
        // Where it ends, set at once underneath, as the switch's own paint will have it.
        let last = looks[looks.count - 1]
        Tokens.Motion.withoutAnimation {
            setColor(glassy ? .clear : last.color, animated: false)
            gradientLayer.startPoint = starts[starts.count - 1]
            gradientLayer.endPoint = ends[ends.count - 1]
            gradientColors = (last.color, last.end ?? last.color)
            gradientLayer.colors = washes[washes.count - 1]
            gradientLayer.opacity = glassy || last.end != nil ? 1 : 0
            grainLayer.opacity = grains[grains.count - 1]
            glassGrain.opacity = grains[grains.count - 1]
        }
        layer.removeAnimation(forKey: "backgroundColor")
        gradientLayer.removeAllAnimations()
        grainLayer.removeAllAnimations()
        keyframes("backgroundColor", bases, on: layer)
        keyframes("colors", washes, on: gradientLayer)
        keyframes("startPoint", starts.map { NSValue(point: $0) }, on: gradientLayer)
        keyframes("endPoint", ends.map { NSValue(point: $0) }, on: gradientLayer)
        // The wash shows all the way, as the swipe drew it; a solid space with no gradient ends with it the same color.
        keyframes("opacity", [Float(1), Float(1)], on: gradientLayer)
        keyframes("opacity", grains, on: grainLayer)
        keyframes("opacity", grains, on: glassGrain)
        // Two see-through spaces in different light and dark: the dark glass goes the rest of the way too.
        if glassy, darkFrom != darkTo, let dark = blendGlassView(), let under = shownGlass {
            let darks = shares.map { darkFrom * (1 - $0) + darkTo * $0 }
            showGlass(darkness: darks[darks.count - 1])
            glassSettlesUntil = began + duration
            keyframes("opacity", darks.map { Float($0) }, on: dark.layer)
            keyframes("opacity", darks.map { Float(Self.lightGlassAlpha(under: $0)) }, on: under.layer)
            if blendGrain.superlayer != nil { keyframes("opacity", grains, on: blendGrain) }
        }
        landing = (next.id, began + duration)
        return zip(shares, looks).map { ($0, $1.color, $1.end) }
    }

    /// The landing's animations taken away, the look staying where they put it.
    private func endLanding() {
        guard landing != nil else { return }
        landing = nil
        for target in [layer, gradientLayer, grainLayer, glassGrain, glassView.layer, clearGlass?.layer, blendGlass?.layer, blendGrain].compactMap({ $0 }) {
            for key in ["backgroundColor", "colors", "startPoint", "endPoint", "opacity"] { target.removeAnimation(forKey: Self.landingKey + key) }
        }
    }

    /// A swipe's look `share` of the way from `space` (its colors `a`) to `next` (`b`): what `paint(_:toward:share:)` draws.
    private static func mixed(_ space: SpaceInfo, _ a: (color: NSColor, end: NSColor?, clear: Bool), toward next: SpaceInfo,
                              _ b: (color: NSColor, end: NSColor?, clear: Bool), share: CGFloat) -> (color: NSColor, end: NSColor?, angle: Double, grain: Double) {
        let color = SpaceInfo.mix(a.color, b.color, by: share)
        let end = a.end == nil && b.end == nil ? nil : SpaceInfo.mix(a.end ?? a.color, b.end ?? b.color, by: share)
        let t = Double(min(max(share, 0), 1))
        let angle = a.end == nil ? next.gradientAngle : b.end == nil ? space.gradientAngle
            : turn(from: space.gradientAngle, to: next.gradientAngle, by: t)
        return (color, end, angle, (space.grain ?? 0) * (1 - t) + (next.grain ?? 0) * t)
    }

    /// A gradient's two points for `angle`, through the middle of the unit square.
    private static func points(angle: Double) -> (CGPoint, CGPoint) {
        let r = angle * .pi / 180
        let dx = cos(r) / 2, dy = sin(r) / 2
        return (CGPoint(x: 0.5 - dx, y: 0.5 - dy), CGPoint(x: 0.5 + dx, y: 0.5 + dy))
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
            carryGrain(glass)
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

    /// The glass draws over the frame's own grain, so it carries its own, kept in step by `setGrain`.
    @available(macOS 26.0, *)
    private func carryGrain(_ glass: NSGlassEffectView) {
        if glass.contentView == nil {
            let content = NSView()
            content.wantsLayer = true
            content.layer?.addSublayer(glassGrain)
            glass.contentView = content
        }
        Tokens.Motion.withoutAnimation { glassGrain.frame = glassGrainBounds }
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
        // At its size and corners already, drawn out of sight, so turning it on only shows it.
        if #available(macOS 26.0, *), let glass = clearGlass as? NSGlassEffectView, glass.isHidden, glass.frame != glassFrame {
            place(glass)
            carryGrain(glass)
            SwipeAhead.draw(glass)
        }
        // And the dark glass that goes over a light one between light and dark spaces, while one shows.
        if blendGlass == nil, shownGlass != nil { _ = blendGlassView() }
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
        // A dark space rests on the glass on top, which has to cover what the one under it does.
        if let blendGlass, let under = shownGlass { place(blend: blendGlass, like: under) }
    }

    #if DEBUG
    /// Tests: the glass shows in a window kept out of sight, so its pictures have it.
    static var debugGlassSeen = false
    #endif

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
        var visible = window?.occlusionState.contains(.visible) ?? true
        #if DEBUG
        if Self.debugGlassSeen { visible = true }
        #endif
        if ScreenLock.shared.isLocked { keptThroughLock = true } else if visible { keptThroughLock = false }
        let on = glassWanted && (visible || keptThroughLock) && !glassIsCovered
        let under = Self.lightGlassAlpha(under: glassDarkness)
        if let clearGlass, !clearGlass.isHidden || on { clearGlass.alphaValue = on ? under : 0 }
        glassView.alphaValue = on ? under : 0
        let dark = on && glassDarkness > 0 ? blendGlassView() : blendGlass
        dark?.alphaValue = on ? glassDarkness : 0
    }

    // MARK: Glass between light and dark

    /// Light or dark, of an appearance.
    private static func look(_ appearance: NSAppearance?) -> NSAppearance.Name {
        (appearance ?? NSApp.effectiveAppearance).bestMatch(from: [.aqua, .darkAqua]) ?? .aqua
    }

    /// The glass shown now: Liquid Glass, or the frosting.
    private var shownGlass: NSView? {
        if let clearGlass, !clearGlass.isHidden { return clearGlass }
        return glassView.isHidden ? nil : glassView
    }

    /// The light or dark of the glass under any blend, as it shows now.
    private var shownGlassLook: NSAppearance.Name {
        shownGlass != nil ? (glassDarkness >= 0.5 ? .darkAqua : .aqua) : Self.look(window?.appearance)
    }

    /// A see-through space's glass is two: one in light under one in dark. A light space shows the light one alone and
    /// a dark space the dark one alone, the other faded all the way out; between two such spaces the dark one fades in
    /// over the light one with the swipe or switch, and the light one goes from under it over the last of the way.
    /// The window server draws a glass in one light or dark at a time, so turning one glass at once showed as the
    /// whole window jumping mid-swipe; and a dark glass over a light one isn't a dark one alone on screen, so swapping
    /// the pair for one glass where a swipe ends showed as the sidebar jumping a moment after landing (#649). Resting
    /// is where the blend ends, with nothing to swap. Two glasses each half-faded let the desktop show through sharp,
    /// so the light one stays whole until the dark one nearly covers it.
    private var blendGlass: NSView?
    /// How dark the glass shows: 0 the light one alone, 1 the dark one alone.
    private var glassDarkness: CGFloat = 0
    /// At rest on a space: the glass is light or dark as the window is, and turns with it.
    private var glassFollowsWindow = true
    /// A settle's fade is running until then.
    private var glassSettlesUntil: CFTimeInterval = 0
    private static let glassFadeKey = "glassDarkness"

    /// How much the light glass shows under the dark one at `darkness`: all of it, then none by the time the dark one
    /// is whole.
    static func lightGlassAlpha(under darkness: CGFloat) -> CGFloat {
        darkness <= 0.8 ? 1 : max(0, min(1, (1 - darkness) / 0.2))
    }
    /// Counts blends, so a fade finishing leaves a newer one alone.
    private var blendTurn = 0
    /// Grain inside the dark glass, as in the clear glass.
    private lazy var blendGrain: CALayer = {
        let grain = CALayer()
        grain.backgroundColor = glassGrain.backgroundColor
        grain.opacity = glassGrain.opacity
        return grain
    }()

    private static func darkness(_ appearance: NSAppearance?) -> CGFloat { look(appearance) == .darkAqua ? 1 : 0 }
    private static func darkness(_ name: NSAppearance.Name) -> CGFloat { name == .darkAqua ? 1 : 0 }

    /// The glass at `darkness`, at once.
    private func showGlass(darkness: CGFloat) {
        glassDarkness = min(max(darkness, 0), 1)
        glassSettlesUntil = 0
        let light = NSAppearance(named: .aqua)
        for glass in [glassView, clearGlass].compactMap({ $0 }) where glass.appearance?.name != .aqua { glass.appearance = light }
        for glass in [glassView, clearGlass, blendGlass].compactMap({ $0 }) { glass.layer?.removeAnimation(forKey: Self.glassFadeKey) }
        Tokens.Motion.withoutAnimation { refreshGlassOcclusion() }
    }

    /// A glass of the shown glass's kind, over it, out of sight until a blend shows it.
    private func blendGlassView() -> NSView? {
        guard let under = shownGlass else { return nil }
        let liquid = under === clearGlass
        if let blendGlass, (blendGlass is NSVisualEffectView) != liquid {
            place(blend: blendGlass, like: under)
            return blendGlass
        }
        blendGlass?.removeFromSuperview()
        let made: NSView
        if #available(macOS 26.0, *), liquid {
            let glass = NSGlassEffectView()
            glass.style = .regular
            let content = NSView()
            content.wantsLayer = true
            content.layer?.addSublayer(blendGrain)
            glass.contentView = content
            made = glass
        } else {
            let frosted = NSVisualEffectView()
            frosted.blendingMode = .behindWindow
            frosted.material = glassView.material
            frosted.state = .followsWindowActiveState
            made = frosted
        }
        made.wantsLayer = true
        // Over the glass under it, under the wash over both.
        made.layer?.zPosition = -2.5
        made.alphaValue = 0
        made.appearance = NSAppearance(named: .darkAqua)
        addSubview(made, positioned: .below, relativeTo: nil)
        blendGlass = made
        place(blend: made, like: under)
        return made
    }

    private func place(blend: NSView, like under: NSView) {
        blend.frame = under.frame
        if #available(macOS 26.0, *), let liquid = blend as? NSGlassEffectView, let shown = under as? NSGlassEffectView {
            if liquid.cornerRadius != shown.cornerRadius { liquid.cornerRadius = shown.cornerRadius }
            Tokens.Motion.withoutAnimation {
                blendGrain.frame = NSRect(origin: .zero, size: blend.frame.size)
                blendGrain.backgroundColor = glassGrain.backgroundColor
                blendGrain.opacity = glassGrain.opacity
            }
        } else if let frosted = blend as? NSVisualEffectView, let shown = under as? NSVisualEffectView {
            if frosted.material != shown.material { frosted.material = shown.material }
            if frosted.maskImage !== shown.maskImage { frosted.maskImage = shown.maskImage }
        }
    }

    /// A fade between light and dark that hasn't finished is left where a newer one finds it.
    private func endBlend() { blendTurn += 1 }

    /// At rest on a space (a switch, or a swipe's fingers lifted): the glass takes the window's light or dark, which
    /// it may just have changed. Animated, it goes there from as far as a swipe had brought it, or from the look shown
    /// before, in step with the color over it, and stays: where the fade ends is the resting glass.
    private func settleGlassLook(wasShown: Bool, before: NSAppearance.Name, kindBefore: Bool?, animated: Bool) {
        let target = Self.darkness(window?.appearance)
        let start = wasShown ? glassDarkness : Self.darkness(before)
        glassFollowsWindow = true
        blendTurn += 1
        let visible = glassWanted && shownGlass.map { $0.alphaValue > 0 || start >= 1 } == true
        guard animated, !Tokens.Motion.reduceMotion, kindBefore == glassLiquid, start != target, visible else {
            showGlass(darkness: target)
            return
        }
        showGlass(darkness: start)
        guard let dark = blendGlassView(), let under = shownGlass else { showGlass(darkness: target); return }
        showGlass(darkness: target)
        let steps = 24
        let along = (0...steps).map { start + (target - start) * CGFloat($0) / CGFloat(steps) }
        func fade(_ values: [CGFloat]) -> CAKeyframeAnimation {
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = values.map { Float($0) }
            fade.calculationMode = .linear
            fade.duration = Tokens.Motion.large
            fade.timingFunction = Tokens.Motion.easeOut
            return fade
        }
        dark.layer?.add(fade(along), forKey: Self.glassFadeKey)
        under.layer?.add(fade(along.map(Self.lightGlassAlpha(under:))), forKey: Self.glassFadeKey)
        glassSettlesUntil = CACurrentMediaTime() + Tokens.Motion.large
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
         "clearFrame": NSStringFromRect(clearGlass?.frame ?? .zero), "frostedFrame": NSStringFromRect(glassView.frame), "darkFrame": NSStringFromRect(blendGlass?.frame ?? .zero), "occlusionVisible": window?.occlusionState.contains(.visible) ?? false,
         "background": window?.backgroundColor.description ?? "", "radius": glassCornerRadius,
         "stacked": glassDarkness > 0 && glassDarkness < 1, "darkOver": glassDarkness,
         "lightUnder": Self.lightGlassAlpha(under: glassDarkness)]
    }

    /// Every glass view the window has made, shown or not, by name.
    var debugGlassViews: [(String, NSView)] {
        [("frosted", glassView as NSView), ("clear", clearGlass), ("dark", blendGlass)].compactMap { name, view in view.map { (name, $0) } }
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
        // Resting, the glass turns with the window (the Mac going dark under a space that follows it).
        if glassFollowsWindow, glassWanted, CACurrentMediaTime() >= glassSettlesUntil {
            let darkness = Self.darkness(window?.appearance)
            if darkness != glassDarkness { showGlass(darkness: darkness) }
        }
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
                if blendGlass != nil { blendGrain.backgroundColor = glassGrain.backgroundColor }
            }
        }
        guard grainLayer.opacity != target || glassGrain.opacity != target else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Tokens.Motion.large)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
        grainLayer.opacity = target
        glassGrain.opacity = target
        if blendGlass != nil { blendGrain.opacity = target }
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
