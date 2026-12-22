import AppKit

/// The Dock and ⌘Tab icon in the hue of the space in front, when Settings › Appearance asks for it (#681).
/// Only the running app's icon changes; the bundle's icon on disk is never written.
final class AppIconTint {
    static let shared = AppIconTint()
    static let defaultsKey = "DockIconFollowsSpace"

    /// Off until turned on.
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? false }
        set {
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
            shared.refresh()
        }
    }

    /// The icon's own hue: every colored pixel of the asset is this navy.
    static let iconHue = Brand.navyHue

    #if DEBUG
    /// For tests: hears each icon set instead of the real Dock (nil is the normal icon).
    static var debugIconSet: ((NSImage?) -> Void)?
    /// For tests: sets the test host's own Dock tile, which has no place in the Dock.
    static var debugUsesTile = false
    #endif

    /// The window the icon follows while none of Zigzag's space windows is key.
    private weak var lastFront: NSWindowController?
    /// The hue the icon was last set to; nil is the normal icon.
    private var applied: Int?
    /// The icon set now, nil for the normal one.
    private(set) var image: NSImage?
    private var cache: [Int: NSImage] = [:]
    private var themeToken: SignalToken?
    private var keyObserver: NSObjectProtocol?

    func start() {
        guard themeToken == nil else { return }
        // Back from the last session with none of them key yet: the window in front.
        if lastFront == nil, let front = WindowManager.shared.keyController, !front.tabManager.isPrivate { lastFront = front }
        themeToken = Brand.themeChanged.observe { [weak self] in self?.refresh() }
        keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Puts the normal icon back, as Zigzag quits.
    func stop() {
        themeToken = nil
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        keyObserver = nil
        if applied != nil { set(nil) }
        applied = nil
    }

    // MARK: Which space

    /// The window whose space the icon wears: the key one, else the one focused last while still open, else the first.
    static func front<Window: AnyObject>(key: Window?, lastFocused: Window?, open: [Window]) -> Window? {
        if let key { return key }
        if let lastFocused, open.contains(where: { $0 === lastFocused }) { return lastFocused }
        return open.first
    }

    /// A window that has a space of yours: a browser window, a Mini or an installed app, never a private one.
    static func spaceOwner(_ window: NSWindow?) -> NSWindowController? {
        guard let controller = window?.windowController else { return nil }
        if let browser = controller as? BrowserWindowController {
            return !browser.tabManager.isPrivate && WindowManager.shared.controllers.contains { $0 === browser } ? browser : nil
        }
        if let mini = controller as? MiniWindowController { return mini.isPrivate ? nil : mini }
        return controller is SpaceTinted ? controller : nil
    }

    static func space(of owner: NSWindowController) -> SpaceInfo? {
        if let browser = owner as? BrowserWindowController { return browser.tabManager.currentSpace }
        return (owner as? SpaceTinted)?.tintSpace
    }

    /// The hue for a space in whole degrees; nil for one that shows the brand navy.
    static func hue(of space: SpaceInfo?) -> Int? {
        guard let hue = Brand.Theme.of(space).hue else { return nil }
        let degrees = Int((hue * 360).rounded()) % 360
        return degrees == Int((iconHue * 360).rounded()) ? nil : degrees
    }

    // MARK: Setting the icon

    func refresh() {
        guard Self.isOn else { return show(hue: nil) }
        let key = Self.spaceOwner(NSApp.keyWindow)
        if let key { lastFront = key }
        var open: [NSWindowController] = WindowManager.shared.controllers.filter { !$0.tabManager.isPrivate }
        if let last = lastFront, !(last is BrowserWindowController), last.window?.isVisible == true { open.append(last) }
        let front = Self.front(key: key, lastFocused: lastFront, open: open)
        show(hue: Self.hue(of: front.flatMap(Self.space(of:))))
    }

    /// Sets the icon for `hue`, only when it differs from the one shown or the Dock has lost it.
    func show(hue: Int?) {
        guard hue != applied || isLost else { return }
        applied = hue
        set(hue.flatMap(tinted(hue:)))
    }

    /// AppKit shows an icon set while running as the Dock tile's content: with none, the Dock shows the normal icon.
    private var isLost: Bool {
        #if DEBUG
        if Self.debugIconSet != nil || !touchesTile { return false }
        #endif
        return image != nil && NSApp.dockTile.contentView == nil
    }

    #if DEBUG
    /// A test host never touches the real Dock.
    private var touchesTile: Bool { DevDefaults.testsData == nil || Self.debugUsesTile }
    #endif

    /// The download bar gave the Dock tile back: the space's icon goes on it again. False with the normal icon.
    func putBack() -> Bool {
        guard let image else { return false }
        set(image)
        return true
    }

    private func set(_ image: NSImage?) {
        self.image = image
        #if DEBUG
        if let hook = Self.debugIconSet { hook(image); return }
        guard touchesTile else { return }
        #endif
        NSApp.applicationIconImage = image
        // The icon took the tile from the download bar, which draws the icon itself.
        DockProgress.shared.iconChanged()
    }

    private func tinted(hue: Int) -> NSImage? {
        if let cached = cache[hue] { return cached }
        guard let image = Self.render(hue: Double(hue) / 360) else { return nil }
        if cache.count >= 12 { cache.removeAll() }
        cache[hue] = image
        return image
    }

    /// The color the icon's navy plate becomes: the space's accent, lifted for golds and oranges, which at the accent's
    /// own lightness read as olive and brown.
    static func plate(hue: Double) -> NSColor {
        let degrees = hue * 360
        let warm = max(0, 1 - abs(degrees - 55) / 40)
        return SpaceColor.shade(hue: hue, luminance: Brand.accentLuminance.light + 0.2 * warm, chroma: 0.16)
    }

    /// The app icon in `hue`, at the Dock's largest size: its navy plate becomes `plate(hue:)`, its shadows and
    /// highlights move with it in OKLab, and the pale ribbon keeps its lightness.
    static func render(hue: Double, pixels: Int = 512) -> NSImage? {
        guard let icon = NSImage(named: NSImage.applicationIconName),
              let navy = Brand.navy.usingColorSpace(.sRGB), let ribbon = Brand.ribbon.usingColorSpace(.sRGB),
              let target = plate(hue: hue).usingColorSpace(.sRGB),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        // Drawn as the Dock draws it, the same picture the normal icon shows.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let from = IconLab(navy), to = IconLab(target), light = IconLab(ribbon).l
        let turn = to.hue - from.hue, chromaScale = to.chroma / max(from.chroma, 0.001)
        let bytes = data.bindMemory(to: UInt8.self, capacity: pixels * pixels * 4)
        for i in stride(from: 0, to: pixels * pixels * 4, by: 4) {
            let a = Double(bytes[i + 3])
            guard a > 0 else { continue }
            var lab = IconLab(r: Double(bytes[i]) / a, g: Double(bytes[i + 1]) / a, b: Double(bytes[i + 2]) / a)
            // 1 at the plate's navy and darker, 0 at the ribbon's pale.
            let weight = min(1, max(0, (light - lab.l) / (light - from.l)))
            let chroma = lab.chroma * (1 + (chromaScale - 1) * weight)
            let h = lab.hue + turn
            lab = IconLab(l: lab.l + (to.l - from.l) * weight, a: chroma * cos(h), b: chroma * sin(h))
            let (r, g, b) = lab.rgb
            bytes[i] = UInt8((min(1, max(0, r)) * a).rounded())
            bytes[i + 1] = UInt8((min(1, max(0, g)) * a).rounded())
            bytes[i + 2] = UInt8((min(1, max(0, b)) * a).rounded())
        }
        guard let tinted = context.makeImage() else { return nil }
        return NSImage(cgImage: tinted, size: NSSize(width: 512, height: 512))
    }
}

/// A color in OKLab, from and to sRGB.
private struct IconLab {
    var l, a, b: Double
    var chroma: Double { hypot(a, b) }
    var hue: Double { atan2(b, a) }

    init(l: Double, a: Double, b: Double) { (self.l, self.a, self.b) = (l, a, b) }

    init(_ color: NSColor) {
        self.init(r: Double(color.redComponent), g: Double(color.greenComponent), b: Double(color.blueComponent))
    }

    init(r: Double, g: Double, b: Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (lr, lg, lb) = (linear(r), linear(g), linear(b))
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        self.init(l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    var rgb: (Double, Double, Double) {
        let l = pow(self.l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(self.l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(self.l - 0.0894841775 * a - 1.2914855480 * b, 3)
        func gamma(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(max(c, 0), 1 / 2.4) - 0.055 }
        return (gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}
