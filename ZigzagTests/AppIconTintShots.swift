import AppKit
import Testing
@testable import Zigzag

/// Pictures of the Dock icon in each space color (#681), on a light and a dark Dock, for review. Drawn, never
/// captured; written to build/test-logs/shots.
@MainActor
struct AppIconTintShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    @Test func everySpaceColorOnALightAndADarkDock() throws {
        let colors = SpaceColor.allCases
        let tile: CGFloat = 128, gap: CGFloat = 16
        let width = gap + CGFloat(colors.count) * (tile + gap)
        let height = (tile + gap * 2) * 2
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let normal = try #require(NSImage(named: NSImage.applicationIconName))
        for (row, ground) in [NSColor(white: 0.93, alpha: 1), NSColor(white: 0.16, alpha: 1)].enumerated() {
            let y = CGFloat(1 - row) * (tile + gap * 2)
            ground.setFill()
            NSRect(x: 0, y: y, width: width, height: tile + gap * 2).fill()
            for (i, color) in colors.enumerated() {
                let hue = AppIconTint.hue(of: SpaceInfo(name: color.name, color: color))
                let icon = try hue.map { try #require(AppIconTint.render(hue: Double($0) / 360)) } ?? normal
                icon.draw(in: NSRect(x: gap + CGFloat(i) * (tile + gap), y: y + gap, width: tile, height: tile))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: Self.shots.appendingPathComponent("app-icon-space-colors.png"))
    }
}
