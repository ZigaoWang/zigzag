import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Pictures of the download rule sheets and a downloads panel row, light and dark, drawn in-process into
/// build/test-logs/shots for review. Nothing here is checked beyond that each picture was drawn.
@MainActor @Suite(.serialized) struct DownloadRuleShots {
    private final class Flipped: NSView {
        override var isFlipped: Bool { true }
    }

    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    /// Draws `rect` of `view` over a plain backdrop and writes it as a PNG.
    private func save(_ view: NSView, _ rect: NSRect, _ name: String, dark: Bool) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.lockFocus()
        NSColor(white: dark ? 0.12 : 0.96, alpha: 1).setFill()
        NSRect(origin: .zero, size: rect.size).fill()
        rep.draw(in: NSRect(origin: .zero, size: rect.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        image.unlockFocus()
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("download-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// Opens the rule sheet in a window of its own and saves its panel.
    private func shootSheet(_ name: String, kind: DownloadRuleAction.Kind, rule: DownloadRule?) throws {
        for dark in [false, true] {
            let host = Flipped(frame: NSRect(x: 0, y: 0, width: 900, height: 900))
            host.wantsLayer = true
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            defer { window.close() }
            DownloadRuleSheet.show(in: host, kind: kind, rule: rule)
            let sheet = try #require(host.subviews.compactMap { $0 as? FormSheet }.last)
            defer { sheet.close(); sheet.removeFromSuperview() }
            sheet.layoutSubtreeIfNeeded()
            let panel = try #require(sheet.subviews.first { $0 is FloatingPanelView })
            try save(sheet, panel.frame.insetBy(dx: -24, dy: -24).intersection(sheet.bounds), name, dark: dark)
        }
    }

    private func openRule(_ place: DownloadRuleAction.OpenPlace?, folder: String = "") -> DownloadRule {
        var action = DownloadRuleAction(kind: .openFile)
        action.openPlace = place
        action.folderPath = folder
        return DownloadRule(name: "PDFs", match: .fileType, pattern: "pdf", action: action)
    }

    private func handoffRule(_ place: DownloadRule.HandoffPlace?) -> DownloadRule {
        var action = DownloadRuleAction(kind: .jsonRPC)
        action.rpcEndpoint = "http://127.0.0.1:6800/jsonrpc"
        action.rpcMethod = "aria2.addTorrent"
        var rule = DownloadRule(name: "Torrents", match: .fileType, pattern: "torrent", action: action, handoffType: .file)
        rule.handoffPlace = place
        return rule
    }

    @Test func shotsOfTheOpenRuleSheet() throws {
        try shootSheet("open-rule-default", kind: .openFile, rule: openRule(nil))
        try shootSheet("open-rule-custom", kind: .openFile, rule: openRule(.custom, folder: "~/Documents"))
        try shootSheet("open-rule-temporary", kind: .openFile, rule: openRule(.temporary))
        var save = openRule(nil, folder: "~/Documents")
        save.action.kind = .saveToFolder
        try shootSheet("save-rule", kind: .saveToFolder, rule: save)
    }

    @Test func shotsOfTheHandoffRuleSheet() throws {
        try shootSheet("handoff-rule-default", kind: .jsonRPC, rule: handoffRule(nil))
        try shootSheet("handoff-rule-temporary", kind: .jsonRPC, rule: handoffRule(.temporary))
    }

    /// A row mid-download: on hover the glyph says a click opens it when it finishes; once clicked it stays.
    @Test func shotsOfARowComingIn() throws {
        for (name, hovered, promised) in [("row-hover", true, false), ("row-promised", false, true)] {
            for dark in [false, true] {
                let item = DownloadItem(filename: "Annual Report 2026.pdf", sourceURL: URL(string: "https://example.com/report.pdf"), isPrivate: false)
                DownloadManager.shared.debugSetState(.downloading, of: item)
                DownloadManager.shared.debugSetProgress(14_200_000, of: 38_500_000, speed: 2_400_000, on: item)
                DownloadManager.shared.debugPromiseOpen(promised, on: item)
                let height = Tokens.Space.x12 + Tokens.Space.x2
                let holder = Flipped(frame: NSRect(x: 0, y: 0, width: 332, height: height + 16))
                holder.wantsLayer = true
                let window = NSWindow(contentRect: holder.frame, styleMask: [.borderless], backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = holder
                defer { window.close() }
                let row = DownloadRowView(frame: NSRect(x: 8, y: 8, width: 316, height: height))
                holder.addSubview(row)
                row.configure(item)
                row.isHovered = hovered
                row.layoutSubtreeIfNeeded()
                try save(holder, holder.bounds, name, dark: dark)
            }
        }
    }
}
