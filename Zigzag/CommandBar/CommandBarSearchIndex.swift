import Darwin
import Foundation

/// One profile's favorites and pinned pages, folded once for fast command bar search and inline completion.
nonisolated struct CommandBarSearchIndex: Sendable {
    nonisolated struct Page: Sendable {
        let id: UUID
        let url: URL
        let title: String
        let isFavorite: Bool
    }

    nonisolated struct Snapshot: Sendable {
        let profileID: UUID
        let generation: UInt64
        let pages: [Page]
    }

    nonisolated struct Row: Sendable {
        let id: UUID
        let url: URL
        let title: String
        let isFavorite: Bool
        let start: Int
        let length: Int
        /// Non-ASCII rows are checked again as the scan compares text, by characters.
        let isASCII: Bool
    }

    nonisolated struct HostGroup: Sendable {
        let scheme: String
        let rawHost: String
        let port: Int?
        let host: String
        let address: String
        var count: Int
        var favoriteCount: Int
        var pinnedCount: Int
        let order: Int
    }

    nonisolated struct HostForm: Sendable {
        let form: String
        let host: String
        let group: Int
    }

    let profileID: UUID
    let generation: UInt64
    let rows: [Row]
    let text: [UInt8]
    /// Full host+port forms and shortened host forms, sorted by form.
    let hostForms: [HostForm]
    let hostGroups: [HostGroup]

    nonisolated static func build(_ snapshot: Snapshot) -> CommandBarSearchIndex {
        var text: [UInt8] = []
        text.reserveCapacity(snapshot.pages.count * 140)
        var rows: [Row] = []
        rows.reserveCapacity(snapshot.pages.count)
        var groups: [String: Int] = [:]
        var hostGroups: [HostGroup] = []
        for (order, page) in snapshot.pages.enumerated() {
            let absolute = page.url.absoluteString
            let start = text.count
            text.append(contentsOf: page.title.utf8)
            text.append(32)
            text.append(contentsOf: absolute.utf8)
            let isASCII = text.withUnsafeMutableBufferPointer { buffer -> Bool in
                guard let base = buffer.baseAddress else { return true }
                let high: UInt64 = 0x8080_8080_8080_8080
                let low7: UInt64 = 0x7F7F_7F7F_7F7F_7F7F
                let addA: UInt64 = 0x3F3F_3F3F_3F3F_3F3F
                let addAboveZ: UInt64 = 0x2525_2525_2525_2525
                let count = buffer.count
                var index = start
                while index + 8 <= count {
                    var word: UInt64 = 0
                    memcpy(&word, base + index, 8)
                    if word & high != 0 { return false }
                    let masked = word & low7
                    let atLeastA = (masked &+ addA) & high
                    let aboveZ = (masked &+ addAboveZ) & high
                    let upper = atLeastA & (aboveZ ^ high)
                    var lowered = word | (upper >> 2)
                    memcpy(base + index, &lowered, 8)
                    index += 8
                }
                while index < count {
                    let byte = base[index]
                    if byte >= 0x80 { return false }
                    if byte >= 65 && byte <= 90 { base[index] = byte &+ 32 }
                    index += 1
                }
                return true
            }
            if !isASCII {
                text.removeSubrange(start..<text.count)
                text.append(contentsOf: (page.title + " " + absolute).lowercased().precomposedStringWithCanonicalMapping.utf8)
            }
            rows.append(Row(id: page.id, url: page.url, title: page.title, isFavorite: page.isFavorite,
                            start: start, length: text.count - start, isASCII: isASCII))

            let parsed: (scheme: String, host: String, port: Int?)
            let host: String
            if let fast = fastAuthority(of: absolute) {
                parsed = fast
                let hasUpper = fast.host.utf8.contains(where: { $0 >= 65 && $0 <= 90 })
                host = hasUpper ? fast.host.lowercased().withoutWWW : fast.host.withoutWWW
            } else if let slow = fallbackAuthority(of: page.url) {
                // The host completion has always matched on, decoded and checked by SiteIdentity.
                parsed = slow
                host = HistoryStore.normalizedHost(page.url)
                guard !host.isEmpty else { continue }
            } else {
                continue
            }
            let scheme = parsed.scheme
            let rawHost = parsed.host
            let port = parsed.port
            let address = port.map { host + ":" + String($0) } ?? host
            if let existing = groups[address] {
                hostGroups[existing].count += 1
                if page.isFavorite { hostGroups[existing].favoriteCount += 1 } else { hostGroups[existing].pinnedCount += 1 }
            } else {
                groups[address] = hostGroups.count
                hostGroups.append(HostGroup(scheme: scheme, rawHost: rawHost, port: port, host: host,
                                            address: address, count: 1, favoriteCount: page.isFavorite ? 1 : 0,
                                            pinnedCount: page.isFavorite ? 0 : 1, order: order))
            }
        }
        var forms: [HostForm] = []
        forms.reserveCapacity(hostGroups.count * 2)
        for (index, group) in hostGroups.enumerated() {
            let port = group.port.map { ":" + String($0) }
            forms.append(HostForm(form: group.address, host: group.host, group: index))
            for short in InlineCompletion.shortenedHosts(group.host) {
                forms.append(HostForm(form: port.map { short + $0 } ?? short, host: group.host, group: index))
            }
        }
        forms.sort { $0.form < $1.form }
        return CommandBarSearchIndex(profileID: snapshot.profileID, generation: snapshot.generation,
                                     rows: rows, text: text, hostForms: forms, hostGroups: hostGroups)
    }

    private nonisolated static func siteURL(scheme: String, host: String, port: Int?) -> URL? {
        let simple = host.utf8.allSatisfy { byte in
            (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
                || byte == 46 || byte == 45 || byte == 95
        }
        if simple {
            var text = scheme + "://" + host
            if let port { text += ":" + String(port) }
            if let url = URL(string: text) { return url }
        }
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.port = port
        return parts.url
    }

    private nonisolated static func fallbackAuthority(of url: URL) -> (scheme: String, host: String, port: Int?)? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty else { return nil }
        return (scheme, host, url.port)
    }

    /// Reads a plain http(s) URL's scheme, host and port from its UTF-8 bytes without building a URL per page.
    private nonisolated static func fastAuthority(of absolute: String) -> (scheme: String, host: String, port: Int?)? {
        absolute.utf8.withContiguousStorageIfAvailable { bytes -> (scheme: String, host: String, port: Int?)? in
            guard let base = bytes.baseAddress else { return nil }
            let count = bytes.count
            let scheme: String
            let start: Int
            if count >= 8, base[0] == 104, base[1] == 116, base[2] == 116, base[3] == 112,
               base[4] == 115, base[5] == 58, base[6] == 47, base[7] == 47 {
                scheme = "https"
                start = 8
            } else if count >= 7, base[0] == 104, base[1] == 116, base[2] == 116, base[3] == 112,
                      base[4] == 58, base[5] == 47, base[6] == 47 {
                scheme = "http"
                start = 7
            } else {
                return nil
            }
            var end = start
            while end < count {
                let byte = base[end]
                if byte == 47 || byte == 63 || byte == 35 { break }
                if byte == 64 || byte == 91 || byte == 93 || byte == 37 || byte >= 0x80 { return nil }
                end += 1
            }
            // A leading dot is no host SiteIdentity accepts; the slow path leaves it out.
            guard end > start, base[start] != 46 else { return nil }
            var hostEnd = end
            var port: Int?
            var colon = -1
            for index in start..<end where base[index] == 58 {
                if colon != -1 { return nil }
                colon = index
            }
            if colon >= 0 {
                hostEnd = colon
                let portStart = colon + 1
                if portStart < end {
                    var value = 0
                    for index in portStart..<end {
                        let byte = base[index]
                        guard byte >= 48 && byte <= 57 else { return nil }
                        value = value * 10 + Int(byte - 48)
                        if value > 65_535 { return nil }
                    }
                    port = value
                }
            }
            guard hostEnd > start else { return nil }
            let host = String(decoding: UnsafeBufferPointer(start: base.advanced(by: start), count: hostEnd - start), as: UTF8.self)
            return (scheme, host, port)
        } ?? nil
    }

    /// Matching entry indices in row order, capped at `limit` when given.
    func matchingIndices(query: String, limit: Int?, includeFavorites: Bool = true, includePinned: Bool = true) -> [Int] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = trimmed.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty, !rows.isEmpty, includeFavorites || includePinned else { return [] }

        var needles: [UInt8] = []
        var spans: [(offset: Int, length: Int)] = []
        var longest = 0
        var longestLength = -1
        for (index, word) in words.enumerated() {
            let bytes = Array(word.precomposedStringWithCanonicalMapping.utf8)
            spans.append((needles.count, bytes.count))
            needles.append(contentsOf: bytes)
            if bytes.count > longestLength {
                longestLength = bytes.count
                longest = index
            }
        }
        let order = words.count == 1 ? [0] : [longest] + (0..<spans.count).filter { $0 != longest }
        let cap = limit ?? Int.max

        return text.withUnsafeBytes { haystack in
            guard let base = haystack.baseAddress, !text.isEmpty else { return [] }
            return needles.withUnsafeBytes { needleBuffer in
                guard let needleBase = needleBuffer.baseAddress else { return [] }
                var result: [Int] = []
                let first = spans[order[0]]
                let firstNeedle = needleBase.advanced(by: first.offset)
                for index in rows.indices {
                    let row = rows[index]
                    if row.isFavorite {
                        guard includeFavorites else { continue }
                    } else {
                        guard includePinned else { continue }
                    }
                    let start = base.advanced(by: row.start)
                    guard memmem(start, row.length, firstNeedle, first.length) != nil else { continue }
                    var all = true
                    for other in order.dropFirst() {
                        let span = spans[other]
                        if memmem(start, row.length, needleBase.advanced(by: span.offset), span.length) == nil {
                            all = false
                            break
                        }
                    }
                    guard all else { continue }
                    if !row.isASCII {
                        let joined = (row.title + " " + row.url.absoluteString).lowercased()
                        guard words.allSatisfy({ joined.contains($0) }) else { continue }
                    }
                    result.append(index)
                    if result.count >= cap { break }
                }
                return result
            }
        }
    }

    /// Kept sites whose full or shortened host form starts with `bare`, in the original row order.
    func hostSites(prefix bare: String, includeFavorites: Bool = true, includePinned: Bool = true) -> [InlineCompletion.Site] {
        let bare = bare.lowercased()
        guard !bare.isEmpty, !hostForms.isEmpty, includeFavorites || includePinned else { return [] }
        var low = 0, high = hostForms.count
        while low < high {
            let mid = (low + high) / 2
            if hostForms[mid].form < bare { low = mid + 1 } else { high = mid }
        }
        var found: [(order: Int, site: InlineCompletion.Site)] = []
        var seen: Set<Int> = []
        var index = low
        while index < hostForms.count, hostForms[index].form.hasPrefix(bare) {
            let form = hostForms[index]
            // Keep the old prefilter for port queries; best only accepts a prefix match anyway.
            if form.host.contains(bare), seen.insert(form.group).inserted {
                let group = hostGroups[form.group]
                let count = (includeFavorites ? group.favoriteCount : 0) + (includePinned ? group.pinnedCount : 0)
                if count > 0, let site = Self.siteURL(scheme: group.scheme, host: group.rawHost, port: group.port) {
                    found.append((group.order, InlineCompletion.Site(url: site, score: Double(count),
                                                                     addressText: group.address, hostText: group.address)))
                }
            }
            index += 1
        }
        found.sort { $0.order < $1.order }
        return found.map(\.site)
    }
}

/// Builds and caches one folded index per profile off the main thread, with a one-entry query memo.
@MainActor
final class CommandBarSearchIndexStore {
    static let shared = CommandBarSearchIndexStore()

    typealias SnapshotProvider = (UUID) -> CommandBarSearchIndex.Snapshot
    typealias IndexBuilder = @Sendable (CommandBarSearchIndex.Snapshot) -> CommandBarSearchIndex

    private struct Memo {
        let profileID: UUID
        let query: String
        let generation: UInt64
        let includeFavorites: Bool
        let includePinned: Bool
        let indices: [Int]
    }

    private struct Build {
        let generation: UInt64
        let started: UInt64
        let task: Task<Void, Never>
    }

    private let snapshotProvider: SnapshotProvider
    private let indexBuilder: IndexBuilder
    private var indexes: [UUID: CommandBarSearchIndex] = [:]
    private var builds: [UUID: Build] = [:]
    private var prepared: Set<UUID> = []
    private var memo: Memo?
    private var changedToken: SignalToken?
    private let rebuild = Debouncer(delay: 0.3, maxWait: 2)
    #if DEBUG
    private(set) var debugSearchScans = 0
    private(set) var debugHostLookups = 0
    /// Test and bench only: makes the next query take the cold scan path.
    func clearMemo() { memo = nil }
    #endif

    init(snapshotProvider: SnapshotProvider? = nil, indexBuilder: IndexBuilder? = nil) {
        self.snapshotProvider = snapshotProvider ?? { profileID in
            CommandBarSearchIndexStore.librarySnapshot(profileID: profileID)
        }
        self.indexBuilder = indexBuilder ?? { snapshot in CommandBarSearchIndex.build(snapshot) }
        changedToken = Library.shared.changed.observe { [weak self] in self?.libraryChanged() }
    }

    static func librarySnapshot(profileID: UUID) -> CommandBarSearchIndex.Snapshot {
        let library = Library.shared
        let generation = library.changeGeneration
        let favorites = library.favorites(in: profileID)
        let favoriteIDs = Set(favorites.map(\.id))
        let spaces = library.spaces(in: profileID)
        var pages: [CommandBarSearchIndex.Page] = []
        pages.reserveCapacity(favorites.count + spaces.reduce(0) { $0 + $1.bookmarks.count })
        pages.append(contentsOf: favorites.map {
            CommandBarSearchIndex.Page(id: $0.id, url: $0.url, title: $0.title, isFavorite: true)
        })
        for space in spaces {
            for bookmark in space.bookmarks {
                pages.append(CommandBarSearchIndex.Page(id: bookmark.id, url: bookmark.url, title: bookmark.title,
                                                        isFavorite: favoriteIDs.contains(bookmark.id)))
            }
        }
        return CommandBarSearchIndex.Snapshot(profileID: profileID, generation: generation, pages: pages)
    }

    /// Starts a build when the profile's index is missing or stale. Returns the task doing it, if any.
    @discardableResult
    func prepare(profileID: UUID) -> Task<Void, Never>? {
        prepared.insert(profileID)
        let generation = Library.shared.changeGeneration
        if let index = indexes[profileID], index.generation == generation { return nil }
        if let build = builds[profileID], build.generation == generation { return build.task }
        let snapshot = snapshotProvider(profileID)
        let started = DispatchTime.now().uptimeNanoseconds
        let builder = indexBuilder
        let builtTask = Task.detached(priority: .utility) { builder(snapshot) }
        let task = Task { @MainActor [weak self] in
            let index = await builtTask.value
            guard let self else { return }
            self.finish(index, started: started)
        }
        builds[profileID] = Build(generation: snapshot.generation, started: started, task: task)
        return task
    }

    /// The current index for a profile, or the last good one while the next builds. Nil only before the first build
    /// finishes (the caller uses the old path).
    func currentIndex(for profileID: UUID) -> CommandBarSearchIndex? {
        let generation = Library.shared.changeGeneration
        if let index = indexes[profileID], index.generation == generation { return index }
        let stale = indexes[profileID]
        let started = builds[profileID]?.started
        _ = prepare(profileID: profileID)
        let delay = started.map { Double(DispatchTime.now().uptimeNanoseconds - $0) / 1_000_000 } ?? 0
        if let stale {
            debugLog(String(format: "cbindex stale profile=%@ generation=%llu delay_ms=%.3f",
                            profileID.uuidString, generation, delay))
            return stale
        }
        debugLog(String(format: "cbindex fallback profile=%@ generation=%llu delay_ms=%.3f",
                        profileID.uuidString, generation, delay))
        return nil
    }

    /// The ready index for a profile, without starting a build.
    func indexIfReady(for profileID: UUID) -> CommandBarSearchIndex? {
        guard let index = indexes[profileID], index.generation == Library.shared.changeGeneration else { return nil }
        return index
    }

    /// Kept sites for an inline completion prefix, or nil when the index is not ready yet.
    func hostSites(prefix bare: String, profileID: UUID, includeFavorites: Bool = true, includePinned: Bool = true) -> [InlineCompletion.Site]? {
        guard includeFavorites || includePinned else { return [] }
        guard let index = currentIndex(for: profileID) else { return nil }
        #if DEBUG
        debugHostLookups += 1
        #endif
        return index.hostSites(prefix: bare, includeFavorites: includeFavorites, includePinned: includePinned)
    }

    /// Matching bookmark rows for a query, or nil when the index is not ready yet.
    func rows(for query: String, profileID: UUID, excluding seen: Set<String>, limit: Int = 3,
              includeFavorites: Bool = true, includePinned: Bool = true) -> [CommandBarSearchIndex.Row]? {
        guard includeFavorites || includePinned else { return [] }
        guard let index = currentIndex(for: profileID) else { return nil }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let indices: [Int]
        if let memo, memo.profileID == profileID, memo.query == trimmed, memo.generation == index.generation,
           memo.includeFavorites == includeFavorites, memo.includePinned == includePinned {
            indices = memo.indices
        } else {
            indices = index.matchingIndices(query: trimmed, limit: 32, includeFavorites: includeFavorites, includePinned: includePinned)
            memo = Memo(profileID: profileID, query: trimmed, generation: index.generation,
                        includeFavorites: includeFavorites, includePinned: includePinned, indices: indices)
            #if DEBUG
            debugSearchScans += 1
            #endif
        }
        func collect(_ list: [Int]) -> [CommandBarSearchIndex.Row] {
            var committed = seen
            var found: [CommandBarSearchIndex.Row] = []
            found.reserveCapacity(limit)
            for entry in list {
                let row = index.rows[entry]
                let key = TabManager.normalize(row.url)
                guard committed.insert(key).inserted else { continue }
                found.append(row)
                if found.count >= limit { break }
            }
            return found
        }
        var result = collect(indices)
        // A stale index can miss pages just added: let the caller scan the live library until the rebuild lands.
        if result.isEmpty, index.generation != Library.shared.changeGeneration { return nil }
        if result.count < limit, indices.count == 32 {
            #if DEBUG
            debugSearchScans += 1
            #endif
            result = collect(index.matchingIndices(query: trimmed, limit: nil, includeFavorites: includeFavorites, includePinned: includePinned))
        }
        return result
    }

    private func finish(_ index: CommandBarSearchIndex, started: UInt64) {
        if builds[index.profileID]?.generation == index.generation { builds[index.profileID] = nil }
        guard index.generation == Library.shared.changeGeneration else { return }
        indexes[index.profileID] = index
        let ms = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        debugLog(String(format: "cbindex build profile=%@ generation=%llu rows=%d host_forms=%d ms=%.3f",
                        index.profileID.uuidString, index.generation, index.rows.count, index.hostForms.count, ms))
    }

    private func libraryChanged() {
        memo = nil
        let listed = Set(Library.shared.profiles.map(\.id))
        prepared.formIntersection(listed)
        // A removed profile's index goes with it.
        indexes = indexes.filter { listed.contains($0.key) }
        // Once a burst of changes (a sync, an import) settles; a query before then starts the build itself.
        rebuild.call { [weak self] in
            guard let self else { return }
            for profileID in Array(self.prepared) { _ = self.prepare(profileID: profileID) }
        }
    }
}
