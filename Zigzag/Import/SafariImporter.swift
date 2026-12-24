import AppKit

/// Safari keeps bookmarks and history behind macOS's Full Disk Access, and its passwords in the Passwords
/// app, which no other app can read. So bookmarks and history come straight over once access is granted, and
/// passwords come from an export the person makes: the Passwords app's CSV, or Safari's "Export Browsing Data"
/// zip (bookmarks, history and passwords in one file).
nonisolated enum SafariImporter {
    static let bundleID = "com.apple.Safari"
    private static var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari", isDirectory: true) }

    /// Whether Zigzag can read Safari's own files right now.
    static var hasAccess: Bool { FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("Bookmarks.plist").path) }

    static func read(_ choice: ChromiumImporter.Choice) -> ImportBatch {
        var batch = ImportBatch()
        if choice.contains(.passwords) {
            batch.problems.append(ImportProblem(message: String(localized: "Safari’s passwords are kept by the Passwords app. Export them there (File › Export All Passwords), then choose the file here.",
                                                                comment: "Note in the Import window. File › Export All Passwords is the Passwords app's own menu wording."),
                                                fix: .exportFromApplePasswords))
        }
        guard choice.contains(.bookmarks) || choice.contains(.history) else { return batch }
        guard hasAccess else {
            batch.problems.append(ImportProblem(message: String(localized: "To bring over Safari’s bookmarks and history, export them from Safari (File › Export Browsing Data to File) and choose that file here. Nothing else needs your permission.",
                                                                comment: "Note in the Import window. File › Export Browsing Data to File is Safari's own menu wording."),
                                                fix: .exportFromApplePasswords))
            return batch
        }
        if choice.contains(.bookmarks) { batch.bookmarks = bookmarks(at: folder.appendingPathComponent("Bookmarks.plist")) }
        if choice.contains(.history) { batch.history = history() }
        return batch
    }

    static func bookmarks(at file: URL) -> [ImportBatch.Bookmark] {
        guard let data = try? Data(contentsOf: file),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return [] }
        var result: [ImportBatch.Bookmark] = []
        // Each page with the folders it was in. Safari's own top folders (Favorites, Bookmarks Menu) aren't yours.
        func walk(_ node: [String: Any], in path: [String], depth: Int, onBar: Bool) {
            // Reading List is a separate idea; it stays in Safari.
            if node["Title"] as? String == "com.apple.ReadingList" { return }
            if node["WebBookmarkType"] as? String == "WebBookmarkTypeLeaf", let string = node["URLString"] as? String,
               let url = URL(string: string), url.scheme == "http" || url.scheme == "https" {
                let title = (node["URIDictionary"] as? [String: Any])?["title"] as? String
                result.append(ImportBatch.Bookmark(url: url, title: title ?? "", folders: path, onBar: onBar))
            }
            for child in node["Children"] as? [[String: Any]] ?? [] {
                let isFolder = child["WebBookmarkType"] as? String == "WebBookmarkTypeList"
                let name = (child["Title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Folder", comment: "Name of an imported folder that had none.")
                // Safari's Favorites, the bar under its address field (#630).
                let bar = onBar || (depth == 0 && child["Title"] as? String == "BookmarksBar")
                walk(child, in: isFolder && depth >= 1 ? path + [name] : path, depth: depth + 1, onBar: bar)
            }
        }
        walk(root, in: [], depth: 0, onBar: false)
        return result
    }

    private static func history() -> [(URL, String, Int, Date)] {
        guard let db = SQLiteReader(folder.appendingPathComponent("History.db")) else { return [] }
        var result: [(URL, String, Int, Date)] = []
        // Safari time: seconds since 2001-01-01.
        db.rows("""
        SELECT i.url, COALESCE(v.title, ''), i.visit_count, MAX(v.visit_time) FROM history_items i
        JOIN history_visits v ON v.history_item = i.id GROUP BY i.id ORDER BY MAX(v.visit_time) DESC LIMIT 50000
        """) { row in
            guard let url = URL(string: row.string(0)), HistoryStore.shouldRecord(url) else { return }
            let seconds = Double(row.int(3))
            result.append((url, row.string(1), Int(row.int(2)), Date(timeIntervalSinceReferenceDate: seconds)))
        }
        return result
    }

    // MARK: Safari's export

    /// The most a Safari export may hold: a few text files. Zip entries that are linked, named outside the folder,
    /// duplicate, encrypted, or larger or more numerous than this are refused before anything is written.
    static let exportLimits = PackageZip.Limits(maxEntries: 256, maxTotalSize: 256 << 20, maxEntrySize: 128 << 20,
                                                 maxDeflateRatio: PackageZip.maxDeflateRatio)
    /// Seconds an export may take to unpack.
    static let exportTimeout: TimeInterval = 30
    /// The picked zip itself, before it is read into memory. Headers and the index make it a little larger than its
    /// contents, never by this much.
    static let exportArchiveLimit = exportLimits.maxTotalSize + (16 << 20)

    /// Unpacks a Safari export under its quotas and timeout. `now` lets a test pin the deadline without waiting.
    static func unpackExport(_ data: Data, into folder: URL, now: Date = Date()) throws {
        try PackageZip.unpack(data, into: folder, limits: exportLimits, deadline: now.addingTimeInterval(exportTimeout))
    }

    /// Safari's "Export Browsing Data" zip: its passwords CSV, bookmarks HTML and history JSON, whichever are in it.
    static func readExport(_ zip: URL) -> ImportBatch {
        var batch = ImportBatch()
        let unreadable = ImportProblem(message: String(localized: "\(zip.lastPathComponent) isn’t a Safari export Zigzag can open. In Safari, choose File › Export Browsing Data to File, then choose the zip it makes.",
                                                              comment: "Problem in the Import window. The placeholder is the file's name; File › Export Browsing Data to File is Safari's own menu wording."),
                                       fix: .none)
        guard let data = try? Data(contentsOf: zip, options: .mappedIfSafe), data.count <= exportArchiveLimit else {
            batch.problems.append(unreadable); return batch
        }
        // Unzipped into a folder only you can open: the export's passwords are in plain text.
        guard let folder = try? ImportScratch.makeFolder("zigzag-safari-") else { batch.problems.append(unreadable); return batch }
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try unpackExport(data, into: folder)
        } catch {
            batch.problems.append(unreadable)
            return batch
        }
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in files {
            switch file.pathExtension.lowercased() {
            case "csv":
                if case .success(let (_, csv)) = CSVImporter.read(file) { batch.logins += csv.logins; batch.problems += csv.problems }
            case "html":
                batch.bookmarks += BookmarksHTML.bookmarks(in: (try? Data(contentsOf: file)).map(BookmarksHTML.text(of:)) ?? "")
            case "json":
                batch.history += historyJSON(file)
            default:
                break
            }
        }
        if batch.logins.isEmpty, batch.bookmarks.isEmpty, batch.history.isEmpty, batch.problems.isEmpty { batch.problems.append(unreadable) }
        return batch
    }

    /// History JSON: entries with a URL, a title and a time, wherever they sit in the file.
    private static func historyJSON(_ file: URL) -> [(URL, String, Int, Date)] {
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var result: [(URL, String, Int, Date)] = []
        func walk(_ value: Any) {
            if let entry = value as? [String: Any], let string = entry["url"] as? String, let url = URL(string: string), HistoryStore.shouldRecord(url) {
                let micros = (entry["time_usec"] as? Double) ?? (entry["time"] as? Double).map { $0 * 1_000_000 } ?? 0
                let date = micros > 0 ? Date(timeIntervalSince1970: micros / 1_000_000) : Date()
                result.append((url, entry["title"] as? String ?? "", (entry["visit_count"] as? Int) ?? 1, date))
            } else if let array = value as? [Any] {
                array.forEach(walk)
            } else if let object = value as? [String: Any] {
                object.values.forEach(walk)
            }
        }
        walk(json)
        return result
    }
}
