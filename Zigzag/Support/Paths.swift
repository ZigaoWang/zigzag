import Foundation
import os

nonisolated enum Paths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // The dev build keeps its data apart from the Zigzag you use.
        let isDev = Bundle.main.bundleIdentifier?.hasSuffix(".dev") ?? false
        var dir = base.appendingPathComponent(isDev ? "Zigzag Dev" : "Zigzag", isDirectory: true)
        #if DEBUG
        // The test host keeps its data apart too, one folder per test process.
        if let tests = DevDefaults.testsData { dir = tests }
        // A second debug copy (for staged screenshots) keeps its own data, apart from the dev build's.
        if let custom = ProcessInfo.processInfo.environment["ZIGZAG_DATA_DIR"], !custom.isEmpty { dir = URL(fileURLWithPath: custom, isDirectory: true) }
        #endif
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func file(_ name: String) -> URL { support.appendingPathComponent(name) }

    #if DEBUG
    /// How many times `directory` or `privateDirectory` ran on the main thread (each touches the disk), for tests.
    static let directoriesMade = OSAllocatedUnfairLock(initialState: 0)
    #endif

    static func directory(_ name: String) -> URL {
        #if DEBUG
        if Thread.isMainThread { directoriesMade.withLock { $0 += 1 } }
        #endif
        let dir = support.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static let library = file("Library.json")
    static let profiles = file("Profiles.json")
    static let session = file("Session.json")
    /// The session each launch found, copied before that launch first saves: read back when `session` can't be.
    static let earlierSession = file("Session.previous.json")
    /// The session a fresh start passed over (#433): History › Reopen Last Session brings it back, and saving the
    /// new session never writes over it.
    static let previousSession = file("SessionBeforeFreshStart.json")
    /// The back/forward lists that go with `previousSession` (#433): copied before the fresh session's saves can
    /// clean them up, and put back when the session is reopened.
    static let previousTabState = privateDirectory("TabStateBeforeFreshStart")
    static let downloads = file("Downloads.json")
    static let downloadRules = file("DownloadRules.json")
    static let history = file("History.sqlite")
    static let favicons = directory("Favicons")
    /// Icons that clearing history set aside, so ⌘Z can put them back. Emptied when Zigzag starts.
    static let setAsideIcons = support.appendingPathComponent("Cleared Icons", isDirectory: true)
    static let tabState = privateDirectory("TabState")
    static let snapshots = privateDirectory("Snapshots")

    /// An owner-only folder (0700) for browsing traces: page snapshots and back/forward lists. Tightens folders older
    /// builds left world-readable.
    static func privateDirectory(_ name: String, in base: URL = support) -> URL {
        #if DEBUG
        if Thread.isMainThread { directoriesMade.withLock { $0 += 1 } }
        #endif
        let dir = base.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir.path, 0o700)
        return dir
    }

    /// Makes a file owner-only (0600).
    static func makePrivate(_ file: URL) { chmod(file.path, 0o600) }

    // MARK: Scripts

    /// Run Script rules' scripts folder, beside Zigzag's data; Show Scripts Folder opens it. Not in Documents: Zigzag
    /// isn't sandboxed, so that would trigger the Documents prompt, and iCloud-synced Documents can drop the executable
    /// bit.
    private static let scriptsFolder = support.appendingPathComponent("Scripts", isDirectory: true)

    /// Created on first access; bare script names refer to it.
    static var scripts: URL {
        try? FileManager.default.createDirectory(at: scriptsFolder, withIntermediateDirectories: true)
        return scriptsFolder
    }

    /// The script a rule names, without disk access: bare names are in the scripts folder; a leading `/` or `~` is used
    /// as is.
    static func script(named name: String) -> URL {
        let expanded = (name as NSString).expandingTildeInPath
        guard !expanded.hasPrefix("/") else { return URL(fileURLWithPath: expanded) }
        return scriptsFolder.appendingPathComponent(expanded)
    }

    /// Stored form for a picked file: scripts in the folder by name (so the rule reads `yt-dlp.sh`), others by full
    /// path.
    static func scriptName(for url: URL) -> String {
        let picked = url.standardizedFileURL
        guard picked.deletingLastPathComponent() == scriptsFolder.standardizedFileURL else { return picked.path }
        return picked.lastPathComponent
    }

    /// Scripts in the folder by name, Finder-sorted, for the sheet's menu. Skips folders and hidden files.
    static func scriptNames() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: scriptsFolder.path)) ?? []
        return names
            .filter { !$0.hasPrefix(".") }
            .filter { !isFolder(scriptsFolder.appendingPathComponent($0)) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }
}

nonisolated enum JSONStore {
    static func load<T: Decodable>(_ type: T.Type, from url: URL, read: (URL) throws -> Data = { try Data(contentsOf: $0) }) -> T? {
        DiskWatch.note()
        var data: Data?
        for attempt in 0..<3 {
            do {
                data = try read(url)
                break
            } catch {
                // A moment's failure (too many files open): read again shortly.
                if isMomentary(error), attempt < 2 { usleep(50_000); continue }
                break
            }
        }
        guard let data else {
            // There but can't be read (its permissions, a disk error, or still failing): set aside too, so a fresh
            // start can't save over it.
            if FileManager.default.fileExists(atPath: url.path) { setAside(url) }
            return nil
        }
        if let value = decode(type, from: data) { return value }
        // There, but unreadable (cut short, or written by a newer Zigzag): kept aside, never written over, so
        // starting fresh can't erase it and it can still be recovered.
        setAside(url)
        return nil
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(type, from: data)
    }

    /// A read that fails for now but may work in a moment: out of file descriptors or memory, interrupted, busy.
    static func isMomentary(_ error: Error) -> Bool {
        let error = error as NSError
        let posix = error.domain == NSPOSIXErrorDomain ? error : error.userInfo[NSUnderlyingErrorKey] as? NSError
        guard let posix, posix.domain == NSPOSIXErrorDomain else { return false }
        return [EMFILE, ENFILE, EINTR, EAGAIN, ENOMEM, EBUSY, ETIMEDOUT].contains(Int32(posix.code))
    }

    /// Whether `load` found the file there but unreadable and set it aside since launch.
    static func wasSetAside(_ url: URL) -> Bool {
        setAsideThisRun.withLock { $0.contains(url.standardizedFileURL.path) }
    }

    private static let setAsideThisRun = OSAllocatedUnfairLock(initialState: Set<String>())

    /// Moves a file that can't be used beside itself, and remembers it for `wasSetAside`.
    static func setAside(_ url: URL) {
        setAsideThisRun.withLock { _ = $0.insert(url.standardizedFileURL.path) }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).\(url.pathExtension)")
        try? FileManager.default.moveItem(at: url, to: aside)
    }

    /// Whether it was written: for what must be on disk before something that can't be undone goes ahead.
    @discardableResult
    static func save<T: Encodable>(_ value: T, to url: URL) -> Bool {
        guard let data = encode(value) else { return false }
        return write(data, to: url)
    }

    /// What `save` writes, for comparing with what was written last.
    static func encode<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        // Keys in a fixed order, so the same value always encodes to the same bytes: the session save skips a write
        // that would change nothing, and that only works if equal sessions compare equal (#89).
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(value)
    }

    @discardableResult
    static func write(_ data: Data, to url: URL) -> Bool {
        DiskWatch.note()
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            tellOnce(error)
            return false
        }
    }

    /// A save that failed (the disk full, a folder you can't write to) is said once a run, in the front window, so
    /// work doesn't go unsaved without anyone knowing.
    private static let told = OSAllocatedUnfairLock(initialState: false)
    private static func tellOnce(_ error: Error) {
        guard told.withLock({ old in defer { old = true }; return !old }) else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
                Toast.show(SaveFailure.message(String(localized: "Zigzag couldn’t save your tabs and spaces", comment: "Toast when Zigzag can't write its library of spaces and tabs; a reason may follow as its own sentence."), error), symbol: "exclamationmark.triangle",
                           duration: 8, in: controller)
            }
        }
    }
}

/// Counts Zigzag's own disk calls made on the main thread, in debug builds, for tests.
nonisolated enum DiskWatch {
    #if DEBUG
    static let onMain = OSAllocatedUnfairLock(initialState: 0)
    static var count: Int { onMain.withLock { $0 } }
    #endif

    @inline(__always) static func note() {
        #if DEBUG
        if Thread.isMainThread { onMain.withLock { $0 += 1 } }
        #endif
    }
}
