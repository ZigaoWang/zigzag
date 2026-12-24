import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Overlay manifest and background for extensions with shims or patches. Each test builds its own temp package.
@MainActor
struct ExtensionOverlayTests {
    private static let prelude = "// Zigzag's prelude\n"

    private struct Fixture {
        let work: URL
        let package: URL
        let overlay: URL
    }

    private static func fixture(_ manifest: [String: Any], files: [String: String] = [:]) throws -> Fixture {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ExtensionOverlayTests-\(UUID().uuidString)")
        let package = work.appendingPathComponent("package"), overlay = work.appendingPathComponent("overlay")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: overlay, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted]).write(to: package.appendingPathComponent("manifest.json"))
        for (path, text) in files {
            let file = package.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        return Fixture(work: work, package: package, overlay: overlay)
    }

    private static func manifest(in overlay: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: overlay.appendingPathComponent("manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private static func background(in overlay: URL) throws -> [String: Any] {
        try #require(try manifest(in: overlay)["background"] as? [String: Any])
    }

    private static func text(_ path: String, in folder: URL) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func mv2BackgroundScriptsRunThePreludeFirst() throws {
        let fixture = try Self.fixture(
            ["manifest_version": 2, "name": "MV2 scripts", "version": "1.0",
             "background": ["scripts": ["js/one.js", "/js/two.js", "./js/one.js"]]],
            files: ["js/one.js": "one();", "js/two.js": "two();"])
        defer { try? FileManager.default.removeItem(at: fixture.work) }

        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        let background = try Self.background(in: fixture.overlay)
        #expect(background["scripts"] == nil)
        #expect(background["page"] as? String == ExtensionStore.backgroundPageFile)
        let page = try Self.text(ExtensionStore.backgroundPageFile, in: fixture.overlay)
        #expect(page.contains(#"<script src="/zigzag-prelude.js"></script>"# + "\n" + #"<script src="/js/one.js"></script>"# + "\n" + #"<script src="/js/two.js"></script>"#))
        #expect(try Self.text("zigzag-prelude.js", in: fixture.overlay) == Self.prelude)
    }

    /// Background scripts are read as UTF-8 like Chrome and Firefox, so "📋 Clip ⌘⇧X" isn't mojibake (#277).
    @Test func backgroundScriptsAreReadAsUTF8() throws {
        let fixture = try Self.fixture(
            ["manifest_version": 3, "name": "Menu glyphs", "version": "1.0", "background": ["scripts": ["bg.js"], "type": "module"]],
            files: ["bg.js": "browser.contextMenus.create({ id: 'clip', title: '📋 Clip ⌘⇧X' });"])
        defer { try? FileManager.default.removeItem(at: fixture.work) }

        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        let page = try Self.text(ExtensionStore.backgroundPageFile, in: fixture.overlay)
        #expect(page.hasPrefix("<!DOCTYPE html>\n<meta charset=\"utf-8\">"))
        #expect(page.contains(#"<script type="module" src="/bg.js"></script>"#))
        // Paths are only attribute values.
        #expect(ExtensionStore.backgroundPage(scripts: [#"a"><b.js"#], modules: false).contains(#"src="/a&quot;&gt;&lt;b.js""#))
        // Scripts also used by a worker are unchanged.
        let worker = try Self.fixture(
            ["manifest_version": 3, "name": "Either", "version": "1.0", "background": ["scripts": ["bg.js"], "preferred_environment": ["service_worker"]]],
            files: ["bg.js": "x();"])
        defer { try? FileManager.default.removeItem(at: worker.work) }
        #expect(ExtensionStore.writeOverlayManifest(in: worker.overlay, from: worker.package, prelude: Self.prelude))
        #expect(try Self.background(in: worker.overlay)["scripts"] as? [String] == ["zigzag-prelude.js", "bg.js"])
    }

    @Test func mv2BackgroundPageGetsThePreludeAheadOfItsScripts() throws {
        let html = """
        <!doctype html>
        <html><head>
        <meta http-equiv="Content-Security-Policy" content="script-src 'self'">
        <!-- <script src="commented-out.js"></script> -->
        <script src="first.js"></script>
        <script src="second.js"></script>
        </head><body></body></html>
        """
        let fixture = try Self.fixture(
            ["manifest_version": 2, "name": "MV2 page", "version": "1.0", "background": ["page": "background.html"]],
            files: ["background.html": html])
        defer { try? FileManager.default.removeItem(at: fixture.work) }

        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        // The key and page are unchanged.
        #expect(try Self.background(in: fixture.overlay)["page"] as? String == "background.html")
        let page = try Self.text("background.html", in: fixture.overlay)
        let tag = #"<script src="/zigzag-prelude.js" data-zigzag-prelude="1"></script>"#
        #expect(page.components(separatedBy: tag).count == 2)
        let tagRange = try #require(page.range(of: tag))
        let comment = try #require(page.range(of: "<!--"))
        let first = try #require(page.range(of: "first.js"))
        let second = try #require(page.range(of: "second.js"))
        // Before the first real script, outside the comment naming one.
        #expect(comment.upperBound < tagRange.lowerBound)
        #expect(tagRange.lowerBound < first.lowerBound)
        #expect(first.lowerBound < second.lowerBound)
        // CSP, URLs and script order are unchanged.
        #expect(page.replacingOccurrences(of: tag, with: "") == html)
    }

    @Test func aBackgroundPageInASubfolderLoadsThePreludeFromTheRoot() throws {
        let html = #"<!doctype html><html><head><script src="../js/app.js"></script></head></html>"#
        let fixture = try Self.fixture(
            ["manifest_version": 2, "name": "Nested page", "version": "1.0", "background": ["page": "pages/background.html"]],
            files: ["pages/background.html": html, "js/app.js": "app();"])
        defer { try? FileManager.default.removeItem(at: fixture.work) }

        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        #expect(try Self.background(in: fixture.overlay)["page"] as? String == "pages/background.html")
        let page = try Self.text("pages/background.html", in: fixture.overlay)
        let tag = #"<script src="/zigzag-prelude.js" data-zigzag-prelude="1"></script>"#
        #expect(page.components(separatedBy: tag).count == 2)
        #expect(FileManager.default.fileExists(atPath: fixture.overlay.appendingPathComponent("zigzag-prelude.js").path))
        #expect(!FileManager.default.fileExists(atPath: fixture.overlay.appendingPathComponent("pages/zigzag-prelude.js").path))
    }

    @Test func thePreludeTagIsInsertedOnce() throws {
        let fixture = try Self.fixture(
            ["manifest_version": 2, "name": "Once", "version": "1.0", "background": ["page": "background.html"]],
            files: ["background.html": #"<html><head><script src="app.js"></script></head></html>"#])
        defer { try? FileManager.default.removeItem(at: fixture.work) }

        // Rebuilt from the package: no second tag.
        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        var page = try Self.text("background.html", in: fixture.overlay)
        #expect(page.components(separatedBy: "data-zigzag-prelude").count == 2)

        // A page already marked is left alone.
        let marked = #"<html><head><script src="/zigzag-prelude.js" data-zigzag-prelude="1"></script><script src="app.js"></script></head></html>"#
        let already = try Self.fixture(
            ["manifest_version": 2, "name": "Marked", "version": "1.0", "background": ["page": "background.html"]],
            files: ["background.html": marked])
        defer { try? FileManager.default.removeItem(at: already.work) }
        #expect(ExtensionStore.writeOverlayManifest(in: already.overlay, from: already.package, prelude: Self.prelude))
        page = try Self.text("background.html", in: already.overlay)
        #expect(page == marked)
    }

    @Test func mv3WorkerStillGetsTheEntryScript() throws {
        let fixture = try Self.fixture(
            ["manifest_version": 3, "name": "Worker", "version": "1.0",
             "background": ["service_worker": "/js/background.js"]],
            files: ["js/background.js": "work();"])
        defer { try? FileManager.default.removeItem(at: fixture.work) }

        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        // Beside the worker, so its relative imports resolve as in Chrome (#393).
        #expect(try Self.background(in: fixture.overlay)["service_worker"] as? String == "js/zigzag-entry.js")
        #expect(try Self.text("js/zigzag-entry.js", in: fixture.overlay) == "importScripts('/zigzag-prelude.js', 'background.js');\n")
        #expect(try Self.text("zigzag-prelude.js", in: fixture.overlay) == Self.prelude)
        #expect(!FileManager.default.fileExists(atPath: fixture.overlay.appendingPathComponent("zigzag-entry.js").path))

        // A worker at the root keeps its entry there.
        let root = try Self.fixture(
            ["manifest_version": 3, "name": "Root worker", "version": "1.0", "background": ["service_worker": "background.js"]],
            files: ["background.js": "work();"])
        defer { try? FileManager.default.removeItem(at: root.work) }
        #expect(ExtensionStore.writeOverlayManifest(in: root.overlay, from: root.package, prelude: Self.prelude))
        #expect(try Self.background(in: root.overlay)["service_worker"] as? String == "zigzag-entry.js")
        #expect(try Self.text("zigzag-entry.js", in: root.overlay) == "importScripts('zigzag-prelude.js', 'background.js');\n")

        // Quotes in a file name stay inside the string.
        #expect(ExtensionStore.workerEntry(for: "a/it's.js", module: false).text == "importScripts('/zigzag-prelude.js', 'it\\'s.js');\n")
        let nested = ExtensionStore.workerEntry(for: "a/b/sw.js", module: true)
        #expect(nested.path == "a/b/zigzag-entry.js")
        #expect(nested.text == "import '/zigzag-prelude.js';\nimport './sw.js';\n")

        // A module worker keeps its imports, prelude first.
        let module = try Self.fixture(
            ["manifest_version": 3, "name": "Module worker", "version": "1.0",
             "background": ["service_worker": "background.js", "type": "module"]],
            files: ["background.js": "export {};"])
        defer { try? FileManager.default.removeItem(at: module.work) }
        #expect(ExtensionStore.writeOverlayManifest(in: module.overlay, from: module.package, prelude: Self.prelude))
        #expect(try Self.text("zigzag-entry.js", in: module.overlay) == "import './zigzag-prelude.js';\nimport './background.js';\n")
        // With no content scripts, bridge.js still runs it in frames and before the files the extension injects.
        #expect(try Self.text(ExtensionBridgeScript.receiversFile, in: module.overlay) == ExtensionBridgeScript.receivers)
    }

    @Test func aManifestWithNoBackgroundStillGetsPatchesAndTheConnectGuard() throws {
        let fixture = try Self.fixture(
            ["manifest_version": 2, "name": "No background", "version": "1.0", "permissions": ["storage"],
             "content_scripts": [["matches": ["https://example.com/*"], "js": ["content.js"]]]],
            files: ["content.js": "content();"])
        defer { try? FileManager.default.removeItem(at: fixture.work) }

        // No background, but the overlay manifest is still written for patches and language fill.
        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        let manifest = try Self.manifest(in: fixture.overlay)
        #expect(manifest["background"] == nil)
        #expect((manifest["permissions"] as? [String])?.contains("nativeMessaging") == true)
        let scripts = try #require((manifest["content_scripts"] as? [[String: Any]])?.first?["js"] as? [String])
        #expect(scripts == [ConnectGuard.file, "content.js"])
        #expect(FileManager.default.fileExists(atPath: fixture.overlay.appendingPathComponent(ConnectGuard.file).path))
        #expect(try Self.text(ExtensionBridgeScript.receiversFile, in: fixture.overlay) == ExtensionBridgeScript.receivers)
    }

    /// Background paths resolve inside the package only; `..` or absolute paths find nothing.
    @Test func backgroundsOutsideThePackageAreRefused() throws {
        let outside = try Self.fixture([:])
        defer { try? FileManager.default.removeItem(at: outside.work) }
        try #"<html><script src="outside.js"></script></html>"#.write(to: outside.work.appendingPathComponent("outside.html"), atomically: true, encoding: .utf8)
        let addresses: [[String: Any]] = [
            ["page": "../outside.html"],
            ["scripts": ["../outside.js", "app.js"]],
            ["service_worker": "../outside.js"],
            ["page": outside.work.appendingPathComponent("outside.html").path],
        ]
        for background in addresses {
            let fixture = try Self.fixture(["manifest_version": 2, "name": "Outside", "version": "1.0", "background": background],
                                           files: ["app.js": "app();"])
            defer { try? FileManager.default.removeItem(at: fixture.work) }
            #expect(!ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
            #expect(!FileManager.default.fileExists(atPath: fixture.overlay.appendingPathComponent("manifest.json").path))
        }
    }

    /// The marker includes an unpacked background page's bytes, so editing it rebuilds the overlay once.
    @Test func editingAnUnpackedBackgroundPageRebuildsItsOverlay() throws {
        let fixture = try Self.fixture(
            ["manifest_version": 2, "name": "Edited page", "version": "1.0", "background": ["page": "background.html"]],
            files: ["background.html": #"<html><head><script src="app.js"></script></head></html>"#])
        defer { try? FileManager.default.removeItem(at: fixture.work) }
        let fill = ExtensionStore.Fills(language: "language", webLocks: "locks", webLocksMark: "mark")
        func signature() -> String {
            ExtensionStore.overlaySignature(prelude: Self.prelude, patches: [], fill: fill, package: fixture.package)
        }

        let first = signature()
        #expect(signature() == first)
        try #"<html><head><script src="edited.js"></script></head></html>"#
            .write(to: fixture.package.appendingPathComponent("background.html"), atomically: true, encoding: .utf8)
        let edited = signature()
        #expect(edited != first)

        // Rebuilt from the edited page, one prelude before its first script.
        #expect(ExtensionStore.writeOverlayManifest(in: fixture.overlay, from: fixture.package, prelude: Self.prelude))
        let page = try Self.text("background.html", in: fixture.overlay)
        #expect(page.contains("edited.js"))
        #expect(page.components(separatedBy: "data-zigzag-prelude").count == 2)
    }

    /// A folder's files, or a rebuilt .crx's, change under the same version: any of them makes a new copy, and nothing else does.
    @Test func anyFileThatChangedMakesANewCopy() throws {
        let fixture = try Self.fixture(
            ["manifest_version": 3, "name": "Files", "version": "1.0", "background": ["service_worker": "background.js"]],
            files: ["background.js": "work();", "js/content.js": "one();"])
        defer { try? FileManager.default.removeItem(at: fixture.work) }
        let fill = ExtensionStore.Fills(language: "language", webLocks: "locks", webLocksMark: "mark")
        func signature(filesChange: Bool = true) -> String {
            ExtensionStore.overlaySignature(prelude: Self.prelude, patches: [], fill: fill, package: fixture.package, filesChange: filesChange)
        }
        var last = signature()
        let stores = signature(filesChange: false)
        func changed() -> Bool {
            defer { last = signature() }
            return signature() != last
        }
        #expect(!changed())
        let script = fixture.package.appendingPathComponent("js/content.js")
        let day = [FileAttributeKey.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)]
        try "edited();".write(to: script, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes(day, ofItemAtPath: script.path)
        #expect(changed())
        // Replaced by one of the same size and time, as a build tool can leave it.
        try "EDITED();".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(day, ofItemAtPath: script.path)
        #expect(changed())
        try "two();".write(to: fixture.package.appendingPathComponent("js/added.js"), atomically: true, encoding: .utf8)
        #expect(changed())
        try FileManager.default.removeItem(at: script)
        #expect(changed())
        // More than its background section: a permission added.
        try JSONSerialization.data(withJSONObject: ["manifest_version": 3, "name": "Files", "version": "1.0", "permissions": ["tabs"],
                                                    "background": ["service_worker": "background.js"]] as [String: Any])
            .write(to: fixture.package.appendingPathComponent("manifest.json"))
        #expect(changed())
        #expect(!changed())
        // What Git and Finder write is no change, and a submodule's .git file hides none of the files after it.
        for folder in [".git/objects", "sub"] {
            try FileManager.default.createDirectory(at: fixture.package.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        for name in [".git/index", ".git/objects/one", ".DS_Store", "js/.DS_Store", "sub/.git"] {
            try name.write(to: fixture.package.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        #expect(!changed())
        for name in ["sub/a.js", "sub/z.js"] {
            try name.write(to: fixture.package.appendingPathComponent(name), atomically: true, encoding: .utf8)
            #expect(changed())
        }
        // A store package's files stay as they came, so its copy isn't checked file by file.
        #expect(signature(filesChange: false) == stores)
    }

    /// Workers and persistent MV2 pages stay awake; MV2 event pages get the prelude without the keepalive port so they can suspend.
    @Test func anMV2EventPageMaySuspendWhileAWorkerStaysAwake() {
        let awake = ExtensionShims.backgroundPrelude(keepsAlive: true)
        let eventPage = ExtensionShims.backgroundPrelude(keepsAlive: false)
        #expect(awake.contains(ExtensionShims.nativeKeepAlive))
        #expect(!eventPage.contains(ExtensionShims.nativeKeepAlive))
        #expect(!eventPage.contains(ExtensionShims.keepAliveHost))
        // The rest of the prelude, including the WebSocket stand-in, still runs.
        #expect(eventPage.contains("class WebSocket"))

        #expect(ExtensionShims.keepsAlive(manifest: ["background": ["service_worker": "worker.js"]]))
        #expect(ExtensionShims.keepsAlive(manifest: ["background": ["page": "background.html"]]))
        #expect(ExtensionShims.keepsAlive(manifest: ["background": ["scripts": ["background.js"]]]))
        #expect(!ExtensionShims.keepsAlive(manifest: ["background": ["page": "background.html", "persistent": false]]))
        #expect(!ExtensionShims.keepsAlive(manifest: ["background": ["scripts": ["background.js"], "persistent": false]]))
        #expect(!ExtensionShims.keepsAlive(manifest: ["name": "No background"]))
    }
}

/// An extension read from a folder, changed there and loaded again: Reload from Its Folder, or Install from File… on
/// the same folder.
@MainActor
@Suite(.serialized)
struct ExtensionFolderTests {
    /// The extension's folder, packages in a folder of the test's own, and profiles on the list, which a reload reaches.
    final class Workspace {
        let package: URL
        private let scratch: URL
        private let before = Library.shared.snapshot
        private var profiles: [Profile] = []
        var id: String { ExtensionStore.unpackedID(for: package) }

        init(_ manifest: [String: Any] = [:], files: [String: String] = [:]) throws {
            scratch = try FileManager.default.scratchFolder("zigzag-folder-extension")
            package = scratch.appendingPathComponent("Extension", isDirectory: true)
            try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
            ExtensionStore.rootOverride = scratch.appendingPathComponent("Extensions", isDirectory: true)
            ExtensionStore.forgetWhatWasRead()
            try write(manifest, files: files)
        }

        /// Writes each file anew in the old one's place, as a build tool or git does.
        func write(_ manifest: [String: Any], files: [String: String] = [:]) throws {
            let fields = (["manifest_version": 3, "name": "Folder", "version": "1.0"] as [String: Any]).merging(manifest) { $1 }
            try JSONSerialization.data(withJSONObject: fields).write(to: package.appendingPathComponent("manifest.json"), options: .atomic)
            for (name, text) in files { try text.write(to: package.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        }

        func addProfile() async -> Profile {
            let profile = Profiles.shared.profile(Library.shared.addProfile(name: "Folder extension").id)
            profiles.append(profile)
            while !profile.extensions.finishedLoading { await Task.yield() }
            return profile
        }

        func cleanUp() {
            for profile in profiles { for id in profile.installs.installedIDs { profile.extensions.unload(id) } }
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            for profile in profiles {
                Library.shared.removeProfile(profile.id)
                Library.shared.finishedRemovingProfile(profile.id)
                try? FileManager.default.removeItem(at: profile.folder)
            }
            Library.shared.restore(before)
            try? FileManager.default.removeItem(at: scratch)
        }
    }

    @Test func reloadRunsTheFolderAsItIsNow() async throws {
        let work = try Workspace(files: ["content.js": "old();"])
        defer { work.cleanUp() }
        let profile = await work.addProfile()
        #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) == "Folder")
        let copy = try #require(profile.installs.overlayDirectory(for: work.id))
        func text(_ name: String) -> String? { try? String(contentsOf: copy.appendingPathComponent(name), encoding: .utf8) }
        #expect(text("content.js") == "old();")

        try work.write(["name": "Rebuilt"], files: ["content.js": "new();", "added.js": "added();"])
        await ExtensionStore.reloadUnpacked(work.id)
        #expect(profile.extensions.context(for: work.id)?.webExtension.displayName == "Rebuilt")
        #expect(text("content.js") == "new();")
        #expect(text("added.js") == "added();")

        // Nothing changed since: the same copy.
        try "mark".write(to: copy.appendingPathComponent("mark.txt"), atomically: true, encoding: .utf8)
        await ExtensionStore.reloadUnpacked(work.id)
        #expect(profile.extensions.context(for: work.id) != nil)
        #expect(text("mark.txt") == "mark")
    }

    /// Under the same version. The copy running keeps what it was allowed, as in Chrome, until it starts again.
    @Test func whatItAsksForStandsUntilItStartsAgain() async throws {
        let work = try Workspace(["permissions": ["storage", "history"]])
        defer { work.cleanUp() }
        let profile = await work.addProfile(), installs = profile.installs
        #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil)
        #expect(installs.approves("history", for: work.id))

        try work.write(["permissions": ["storage"], "optional_permissions": ["bookmarks"]])
        // As when Zigzag comes to the front.
        ExtensionStore.forgetWhatWasRead()
        #expect(installs.approves("history", for: work.id))
        #expect(!installs.someEnabledExtensionDeclares("bookmarks"))

        await ExtensionStore.reloadUnpacked(work.id)
        #expect(!installs.approves("history", for: work.id))
        #expect(installs.someEnabledExtensionDeclares("bookmarks"))
        #expect(ExtensionStore.declaredPermissions(work.id).optional == ["bookmarks"])
    }

    @Test func addingTheFolderAgainKeepsItsChoicesAndRunsItsFiles() async throws {
        let first: [String: Any] = ["permissions": ["storage"], "optional_permissions": ["nativeMessaging"], "host_permissions": ["https://a.example/*"]]
        let work = try Workspace(first, files: ["content.js": "old();"])
        defer { work.cleanUp() }
        let profile = await work.addProfile(), installs = profile.installs
        #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil)
        // Chosen since: a site excluded, native messaging allowed.
        installs.addExcludedSite(work.id, "bank.example")
        installs.update(work.id) { $0.grantedPermissions = (($0.grantedPermissions ?? []) + ["nativeMessaging"]).sorted() }

        // A folder that can't be read changes nothing.
        try Data("broken".utf8).write(to: work.package.appendingPathComponent("manifest.json"))
        #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) == nil)
        #expect(profile.extensions.context(for: work.id) != nil)
        #expect(installs.excludedSites(work.id) == ["bank.example"])

        try work.write(first.merging(["version": "2.0", "permissions": ["storage", "history"],
                                      "host_permissions": ["https://a.example/*", "https://b.example/*"]]) { $1 }, files: ["content.js": "new();"])
        installs.setEnabled(work.id, false)
        #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) == "Folder")
        #expect(profile.extensions.context(for: work.id)?.webExtension.version == "2.0")
        let copy = try #require(installs.overlayDirectory(for: work.id))
        #expect(try String(contentsOf: copy.appendingPathComponent("content.js"), encoding: .utf8) == "new();")
        let state = try #require(installs.state(work.id))
        #expect(state.enabled)
        #expect(state.excludedSites == ["bank.example"])
        #expect(state.grantedPermissions == ["history", "nativeMessaging", "storage"])
        #expect(state.grantedMatchPatterns == ["https://a.example/*", "https://b.example/*"])
    }

    @Test func addingTheFolderAgainReachesEveryProfileRunningIt() async throws {
        let work = try Workspace()
        defer { work.cleanUp() }
        let profile = await work.addProfile(), other = await work.addProfile(), off = await work.addProfile()
        for each in [profile, other, off] { #expect(await ExtensionStore.loadUnpacked(work.package, in: each) != nil) }
        off.installs.setEnabled(work.id, false)
        try work.write(["version": "2.0"])
        #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil)
        #expect(profile.extensions.context(for: work.id)?.webExtension.version == "2.0")
        #expect(other.extensions.context(for: work.id)?.webExtension.version == "2.0")
        #expect(off.extensions.context(for: work.id) == nil)
        #expect(!off.installs.isEnabled(work.id))
    }

    /// Unzipped over the last one: it has the same ID, from the path. `elsewhere`: added in a profile that had neither.
    @Test(arguments: [false, true]) func anotherExtensionInTheFolderIsNotTrustedAsTheLast(elsewhere: Bool) async throws {
        let asks: [String: Any] = ["permissions": ["storage", "proxy"], "optional_permissions": ["nativeMessaging"],
                                   "host_permissions": ["https://a.example/*"], "optional_host_permissions": ["https://b.example/*"]]
        let work = try Workspace(asks)
        defer { work.cleanUp() }
        let had = [await work.addProfile(), await work.addProfile()]
        let value: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["scheme": "http", "host": "127.0.0.1", "port": 9]]]
        for profile in had {
            #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil)
            profile.installs.addExcludedSite(work.id, "bank.example")
            profile.installs.update(work.id) {
                $0.grantedPermissions = (($0.grantedPermissions ?? []) + ["nativeMessaging"]).sorted()
                $0.requestedMatchPatterns = ["https://b.example/*"]
                $0.localReceivers = true
                $0.allowsPrivate = true
            }
        }
        for profile in had {
            _ = try await profile.extensions.bridge.proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
            #expect(profile.store.proxyConfigurations.count == 1)
        }

        try work.write(asks.merging(["name": "Another"]) { $1 })
        let adding = elsewhere ? await work.addProfile() : had[0]
        #expect(await ExtensionStore.loadUnpacked(work.package, in: adding) == "Another")
        for profile in had {
            let context = try #require(profile.extensions.context(for: work.id))
            #expect(context.webExtension.displayName == "Another")
            #expect(!context.hasAccessToPrivateData)
            let state = try #require(profile.installs.state(work.id))
            #expect(state.allowsPrivate == nil)
            #expect(state.localReceivers == nil)
            #expect(state.requestedMatchPatterns == nil)
            #expect(state.grantedPermissions == ["proxy", "storage"])
            #expect(state.grantedMatchPatterns == ["https://a.example/*"])
            #expect(profile.store.proxyConfigurations.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: profile.installs.folder(for: work.id).appendingPathComponent("proxy.json").path))
            // Where it may not run is your limit, whichever is there.
            #expect(state.excludedSites == ["bank.example"])
        }
    }

    @Test func reloadKeepsItsProxyOn() async throws {
        let work = try Workspace(["permissions": ["proxy"]])
        defer { work.cleanUp() }
        let profile = await work.addProfile()
        #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil)
        let value: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["scheme": "http", "host": "127.0.0.1", "port": 9]]]
        _ = try await profile.extensions.bridge.proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
        await ExtensionStore.reloadUnpacked(work.id)
        #expect(profile.extensions.context(for: work.id) != nil)
        #expect(profile.store.proxyConfigurations.count == 1)
        #expect(FileManager.default.fileExists(atPath: profile.installs.folder(for: work.id).appendingPathComponent("proxy.json").path))
    }
}
