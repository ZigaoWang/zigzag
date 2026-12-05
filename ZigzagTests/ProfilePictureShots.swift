import AppKit
import Testing
@testable import Zigzag

/// A profile's picture at a menu's size and a list's, on light and dark, in a deep, a mid and a pale color. Written to
/// build/test-logs/shots as `profile-picture.png`.
@MainActor @Suite(.serialized)
struct ProfilePictureShots {
    @Test func aProfileIsARoundPictureInItsColor() throws {
        let colors: [NSColor] = [Tokens.Color.hex(0x5B7FD6), Tokens.Color.hex(0x7FA36B), Tokens.Color.hex(0xF4F1EA), Tokens.Color.hex(0x2B2B30)]
        let sides: [CGFloat] = [Tokens.Metric.favicon, SettingsItemRow.tileSide]
        let scale: CGFloat = 4, cell: CGFloat = 48
        let size = NSSize(width: cell * CGFloat(colors.count), height: cell * 4)
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, dark) in [false, false, true, true].enumerated() {
            NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                (dark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.96, alpha: 1)).setFill()
                NSRect(x: 0, y: cell * CGFloat(3 - row), width: size.width, height: cell).fill()
                let side = sides[row % 2]
                for (column, color) in colors.enumerated() {
                    let image = ProfileSheets.tile(swatch: color, side: side)
                    #expect(image.size == NSSize(width: side, height: side))
                    image.draw(in: NSRect(x: cell * CGFloat(column) + (cell - side) / 2, y: cell * CGFloat(3 - row) + (cell - side) / 2, width: side, height: side))
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("profile-picture.png"))
    }
}
