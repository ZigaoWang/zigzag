import Foundation
import os

/// The in-memory schema for a live debug recording (Help › Start Debug Recording): timestamped, allowlist-first events
/// from Zigzag's own transitions and diagnostics. Nothing is written to disk while a recording runs; every value that
/// names a site or page is reduced to its scheme and host (and private windows omit site and page data altogether),
/// error text loses links, emails, tokens and control characters, and the whole trace is bounded by category quotas
/// and a hard byte cap. The recording is plain text, local only, and never uploaded automatically.
nonisolated enum DebugTrace {
    /// A recording is a short timeline: one allowlisted kind of event per line, with at most one category quota each.
    enum Category: String, CaseIterable, Sendable, Codable {
        case appWindow = "window"
        case navigation
        case action
        case runtime
        case input
        case display
        case fullscreen
        case media

        /// A small recording even when one page or input stream is busy: each category has room of its own.
        var defaultQuota: Int {
            switch self {
            case .appWindow: 180
            case .navigation: 220
            case .action: 160
            case .runtime: 220
            case .input: 260
            case .display: 50
            case .fullscreen: 120
            case .media: 120
            }
        }
    }

    /// Every event kind the recorder accepts. Callers pass no free-form event names: an unknown event cannot enter the
    /// trace, and each known kind belongs to exactly one category.
    enum Kind: String, CaseIterable, Sendable {
        case appActivated = "app activated"
        case appDeactivated = "app deactivated"
        case appHidden = "app hidden"
        case windowOpened = "window opened"
        case windowClosed = "window closed"
        case windowBecameKey = "window became key"
        case windowResignedKey = "window resigned key"
        case windowBecameMain = "window became main"
        case windowResignedMain = "window resigned main"
        case tabSelected = "tab selected"
        case tabStructureChanged = "tab structure changed"
        case spaceSwitched = "space switched"
        case action = "action"
        case loadStarted = "load started"
        case loadRedirected = "load redirected"
        case loadResponse = "load response"
        case loadCommitted = "load committed"
        case loadFinished = "load finished"
        case loadFailed = "load failed"
        case loadCancelled = "load cancelled"
        case contentProcessTerminated = "content process terminated"
        case diagnostic = "diagnostic"
        case extensionReport = "extension report"
        case extensionPageError = "extension page error"
        case extensionLoadFailed = "extension load failed"
        case backgroundStartFailed = "extension background failed to start"
        case extensionCallFailed = "extension call failed"
        case extensionCallRefused = "extension call refused"
        case extensionReconnects = "extension reconnects per second"
        case socketRefused = "extension socket refused"
        case socketDropped = "extension socket dropped"
        case socketFailed = "extension socket failed"
        case stall = "stall"
        case slowStep = "slow step"
        case freeze = "freeze"
        case pageError = "page error"
        case pageRejection = "page rejection"
        case failedRequest = "failed request"
        case framePacing = "frame pacing"
        case input = "input"
        case displayChanged = "display changed"
        case activeSpaceChanged = "active space changed"
        case windowFullScreenEntered = "window full screen entered"
        case windowFullScreenExited = "window full screen exited"
        case windowFullScreenFailed = "window full screen failed"
        case pageFullScreenEntered = "page full screen entered"
        case pageFullScreenExited = "page full screen exited"
        case pictureInPictureEntered = "picture in picture entered"
        case pictureInPictureExited = "picture in picture exited"
        case miniPlayerEntered = "mini player entered"
        case miniPlayerExited = "mini player exited"

        var category: Category {
            switch self {
            case .appActivated, .appDeactivated, .appHidden, .windowOpened, .windowClosed, .windowBecameKey,
                 .windowResignedKey, .windowBecameMain, .windowResignedMain:
                .appWindow
            case .tabSelected, .tabStructureChanged, .spaceSwitched, .loadStarted, .loadRedirected, .loadResponse,
                 .loadCommitted, .loadFinished, .loadFailed, .loadCancelled, .contentProcessTerminated:
                .navigation
            case .action:
                .action
            case .diagnostic, .stall, .slowStep, .freeze, .pageError, .pageRejection, .failedRequest, .framePacing,
                 .extensionReport, .extensionPageError, .extensionLoadFailed, .backgroundStartFailed, .extensionCallFailed,
                 .extensionCallRefused, .extensionReconnects, .socketRefused, .socketDropped, .socketFailed:
                .runtime
            case .input:
                .input
            case .displayChanged, .activeSpaceChanged:
                .display
            case .windowFullScreenEntered, .windowFullScreenExited, .windowFullScreenFailed,
                 .pageFullScreenEntered, .pageFullScreenExited:
                .fullscreen
            case .pictureInPictureEntered, .pictureInPictureExited, .miniPlayerEntered, .miniPlayerExited:
                .media
            }
        }
    }

    enum StopReason: String, Sendable {
        case deadline
        case manual
    }

    struct Limits: Sendable, Equatable {
        /// Hard cap for the finished recording, header and truncation marker included (2 MB by default).
        var maxBytes = 2 * 1024 * 1024
        var perCategory: [Category: Int] = Dictionary(uniqueKeysWithValues: Category.allCases.map { ($0, $0.defaultQuota) })
        var maxDetailLength = 500
        var coalesceWindow: TimeInterval = 1

        static let `default` = Limits()

        func quota(for category: Category) -> Int {
            max(0, perCategory[category] ?? category.defaultQuota)
        }
    }

    struct Entry: Equatable, Sendable {
        var offsetMS: Int
        var lastMS: Int
        var wall: Date
        var category: Category
        var kind: Kind
        var site: String?
        var detail: String?
        var isPrivate: Bool
        var count: Int
    }

    /// Writes the trace into a bounded ring buffer, under a lock: hooks come from the main thread and from background
    /// diagnostics alike. No disk I/O happens here.
    final class Recorder: @unchecked Sendable {
        struct State: Sendable {
            var entries: [Entry] = []
            var counts: [Category: Int] = [:]
            var omittedNew: [Category: Int] = [:]
            var evictedOld = 0
            var bytes = 0
            var truncated = false
        }

        private let limits: Limits
        private let deadline: TimeInterval
        private let startedWall: Date
        private let startedMonotonic: TimeInterval
        private let monotonic: @Sendable () -> TimeInterval
        private let wall: @Sendable () -> Date
        private let state = OSAllocatedUnfairLock(initialState: State())

        init(limits: Limits = .default, deadline: TimeInterval = .infinity,
             monotonic: @escaping @Sendable () -> TimeInterval = { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 },
             wall: @escaping @Sendable () -> Date = { Date() }) {
            self.limits = limits
            self.deadline = deadline
            self.monotonic = monotonic
            self.wall = wall
            self.startedWall = wall()
            self.startedMonotonic = monotonic()
        }

        var started: Date { startedWall }

        /// Adds an allowlisted event. Repeats in a row within `coalesceWindow` become one line with a count; a full
        /// category omits newer events with a visible truncation marker; the ring buffer drops the oldest entries to
        /// stay within the byte cap.
        @discardableResult
        func record(_ kind: Kind, _ detail: String? = nil, site: String? = nil, isPrivate: Bool = false) -> Bool {
            let now = monotonic()
            guard now < deadline else { return false }
            let wallNow = wall()
            let offsetMS = max(0, Int(((now - startedMonotonic) * 1000).rounded()))
            let safeSite = isPrivate ? nil : DebugTrace.sanitizeSite(site)
            let safeDetail: String? = isPrivate ? nil : detail.flatMap {
                // Page and extension messages can quote anything, including what someone typed.
                switch kind {
                case .diagnostic, .pageError, .pageRejection, .extensionReport, .extensionPageError, .extensionLoadFailed,
                     .backgroundStartFailed, .extensionCallFailed, .extensionCallRefused, .socketRefused, .socketDropped, .socketFailed:
                    return nil
                case .loadFailed, .loadCancelled, .extensionReconnects:
                    return Int($0).map { String($0) }
                case .failedRequest:
                    guard let status = Int($0), (400...599).contains(status) else { return nil }
                    return String(status)
                default: break
                }
                let cleaned = DebugTrace.cleanText($0, limit: limits.maxDetailLength)
                return cleaned.isEmpty ? nil : cleaned
            }
            let entry = Entry(offsetMS: offsetMS, lastMS: offsetMS, wall: wallNow, category: kind.category, kind: kind,
                              site: safeSite, detail: safeDetail, isPrivate: isPrivate, count: 1)
            return state.withLock { s in
                let windowMS = Int((limits.coalesceWindow * 1000).rounded())
                if let index = s.entries.indices.last, var last = s.entries.last,
                   last.kind == entry.kind, last.category == entry.category, last.site == entry.site,
                   last.detail == entry.detail, last.isPrivate == entry.isPrivate, offsetMS - last.lastMS <= windowMS {
                    let oldBytes = Self.lineBytes(last, maxDetail: limits.maxDetailLength)
                    last.count += 1
                    last.lastMS = offsetMS
                    s.entries[index] = last
                    let newBytes = Self.lineBytes(last, maxDetail: limits.maxDetailLength)
                    s.bytes += newBytes - oldBytes
                    cap(&s)
                    return true
                }
                let quota = limits.quota(for: entry.category)
                guard s.counts[entry.category, default: 0] < quota else {
                    s.omittedNew[entry.category, default: 0] += 1
                    s.truncated = true
                    return false
                }
                s.counts[entry.category, default: 0] += 1
                s.entries.append(entry)
                s.bytes += Self.lineBytes(entry, maxDetail: limits.maxDetailLength)
                cap(&s)
                // cap only drops from the front, so a nonempty buffer still holds the entry just appended.
                return !s.entries.isEmpty
            }
        }

        private func cap(_ s: inout State) {
            while s.bytes > limits.maxBytes, !s.entries.isEmpty {
                let removed = s.entries.removeFirst()
                s.counts[removed.category, default: 1] -= 1
                s.bytes -= Self.lineBytes(removed, maxDetail: limits.maxDetailLength)
                s.evictedOld += 1
                s.truncated = true
            }
            if s.bytes < 0 { s.bytes = 0 }
        }

        /// A snapshot of the entries and what the limits left out, for the final off-main write and for tests.
        func snapshot() -> State { state.withLock { $0 } }

        var entries: [Entry] { snapshot().entries }

        var truncated: Bool { snapshot().truncated }

        /// The finished plain-text recording. It never exceeds `limits.maxBytes`; if the header and marker need room,
        /// the oldest lines go too, and the marker says so.
        func render(duration: TimeInterval, stopReason: StopReason, build: String? = nil) -> String {
            var s = snapshot()
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let started = formatter.string(from: startedWall)

            func header(_ state: State) -> String {
                var lines = [
                    "Zigzag debug recording",
                    "Format: 1",
                    "Started: \(started)",
                    "Duration: \(Self.seconds(duration))",
                    "Stop: \(stopReason.rawValue)",
                    "Build: \(build ?? DebugTrace.build)",
                ]
                let truncation = Self.truncationText(state)
                if !truncation.isEmpty { lines.append("Truncated: \(truncation)") }
                lines.append("Privacy: local only; never uploaded automatically. URLs show scheme and host; private windows omit site and page data.")
                return lines.joined(separator: "\n") + "\n\n"
            }
            func body(_ state: State) -> String {
                var lines = state.entries.map { Self.line($0, formatter: formatter) }
                let truncation = Self.truncationText(state)
                if !truncation.isEmpty {
                    lines.append("-- truncated: \(truncation) --")
                }
                return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
            }

            var text = header(s) + body(s)
            while Data(text.utf8).count > limits.maxBytes, !s.entries.isEmpty {
                let removed = s.entries.removeFirst()
                s.counts[removed.category, default: 1] -= 1
                s.evictedOld += 1
                s.truncated = true
                text = header(s) + body(s)
            }
            if Data(text.utf8).count > limits.maxBytes {
                // Only possible when the configured cap is smaller than the header itself (tests): keep it a valid
                // UTF-8 prefix within the cap.
                var cut = String(text.prefix(max(0, limits.maxBytes)))
                while Data(cut.utf8).count > limits.maxBytes, !cut.isEmpty { cut.removeLast() }
                return cut
            }
            return text
        }

        private static func seconds(_ duration: TimeInterval) -> String {
            String(format: "%.1f s", locale: Locale(identifier: "en_US_POSIX"), max(0, duration))
        }

        private static func line(_ entry: Entry, formatter: ISO8601DateFormatter) -> String {
            line(entry, maxDetail: .max, formatter: formatter)
        }

        private static func line(_ entry: Entry, maxDetail: Int, formatter: ISO8601DateFormatter? = nil) -> String {
            let time = formatter?.string(from: entry.wall) ?? ""
            var parts = [String(format: "+%06d ms", entry.offsetMS), time, entry.category.rawValue, entry.kind.rawValue]
            if entry.isPrivate { parts.append("private=yes") }
            if let site = entry.site { parts.append("site=\(site)") }
            if let detail = entry.detail {
                let limit = maxDetail == .max ? detail.count : maxDetail
                parts.append(String(detail.prefix(limit)))
            }
            var line = parts.joined(separator: "  ")
            if entry.count > 1 { line += " (×\(entry.count))" }
            return line
        }

        private static func lineBytes(_ entry: Entry, maxDetail: Int) -> Int {
            Data((line(entry, maxDetail: maxDetail) + "\n").utf8).count
        }

        private static func truncationText(_ s: State) -> String {
            var pieces: [String] = []
            if s.evictedOld > 0 { pieces.append("dropped \(s.evictedOld) oldest") }
            let omitted = s.omittedNew.filter { $0.value > 0 }.sorted { $0.key.rawValue < $1.key.rawValue }
                .map { "\($0.key.rawValue) \($0.value)" }
            if !omitted.isEmpty { pieces.append("omitted newer: " + omitted.joined(separator: ", ")) }
            return pieces.joined(separator: "; ")
        }

        /// The build string shown in the recording's header, read without touching the disk.
        static var build: String {
            let info = Bundle.main.infoDictionary
            return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        }
    }

    // MARK: - Sanitizing

    /// A URL as the trace may keep it: scheme and host only, lowercased. Everything that can name a page, a path, a
    /// query, a fragment or a login is dropped.
    static func sanitizeURL(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return nil }
        if let host = url.host?.lowercased(), !host.isEmpty {
            return "\(scheme)://\(host)"
        }
        return "\(scheme):"
    }

    /// A host from a URL or bare host name, or nil when the value isn't something that can safely be a site. Private
    /// windows never reach this.
    static func sanitizeSite(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let host: String?
        if trimmed.contains("://") {
            guard let url = URL(string: trimmed), let found = url.host, !found.isEmpty else { return nil }
            host = found
        } else if let url = URL(string: "https://\(trimmed)"), url.user == nil, url.password == nil,
                  let found = url.host, !found.isEmpty {
            host = found
        } else if trimmed.contains("@") {
            // An email or userinfo is never a site: don't let the `https://` fallback reduce it to the domain.
            return nil
        } else {
            host = trimmed
        }
        guard var host else { return nil }
        host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if host.hasPrefix("www.") { host.removeFirst(4) }
        guard !host.isEmpty, host.count <= 253 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-:[]")
        guard host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return host
    }

    /// An action or command name: a selector or command-bar id with identifiers normalised, never typed text.
    static func sanitizeActionName(_ name: String) -> String? {
        var out = name.trimmingCharacters(in: .whitespacesAndNewlines)
        while out.hasSuffix(":") { out.removeLast() }
        if let uuid = try? NSRegularExpression(pattern: #"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"#) {
            let range = NSRange(out.startIndex..., in: out)
            out = uuid.stringByReplacingMatches(in: out, range: range, withTemplate: "<id>")
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:+-<>")
        out = String(out.unicodeScalars.filter { allowed.contains($0) })
        guard !out.isEmpty else { return nil }
        return String(out.prefix(80))
    }

    /// A short MIME category, never the server's raw header.
    static func mimeCategory(_ mime: String?) -> String {
        guard let raw = mime?.split(separator: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return "none"
        }
        switch raw {
        case "text/html", "application/xhtml+xml": return "html"
        case "application/pdf": return "pdf"
        case "application/javascript", "text/javascript", "application/ecmascript", "text/ecmascript": return "script"
        case "application/json": return "json"
        case "application/xml", "text/xml": return "xml"
        default:
            if raw.hasPrefix("image/") { return "image" }
            if raw.hasPrefix("audio/") || raw.hasPrefix("video/") { return "media" }
            if raw.hasPrefix("text/") { return "text" }
            if raw.hasSuffix("+json") { return "json" }
            if raw.hasSuffix("+xml") { return "xml" }
            return "other"
        }
    }

    /// An HTTP status for the trace, or "none"; anything outside a real status code is dropped.
    static func statusText(_ status: Int?) -> String {
        guard let status, (100...599).contains(status) else { return "none" }
        return "\(status) (\(status / 100)xx)"
    }

    /// Plain text that may quote a page, an error or a site: control and bidi characters removed, links reduced to
    /// scheme and host, emails and token values redacted, whitespace collapsed, then capped.
    static func cleanText(_ text: String, limit: Int = 500) -> String {
        var cleaned = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned, .privateUse:
                cleaned.append(" ")
            default:
                cleaned.append(scalar)
            }
        }
        var out = String(cleaned)
        out = replaceURLs(in: out)
        out = replace(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, in: out, with: "(email)")
        out = replace(pattern: #"(?i)\b(?:bearer|basic)\s+[A-Za-z0-9._~+/=-]+"#, in: out, with: "(redacted)")
        out = replace(pattern: #"\beyJ[A-Za-z0-9_-]*\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*\b"#, in: out, with: "(token)")
        out = replace(pattern: #"\b(?:gh[pousr]_[A-Za-z0-9]{10,}|github_pat_[A-Za-z0-9_]{10,}|sk-[A-Za-z0-9_-]{10,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{20,})\b"#,
                      in: out, with: "(token)")
        out = replace(pattern: #"(?i)\b(?:access[_-]?token|refresh[_-]?token|id[_-]?token|token|api[_-]?key|apikey|secret|password|passwd|authorization|cookie|session[_-]?id)\s*[:=]\s*["']?[^\s"'&;,]+["']?"#,
                      in: out, with: "(redacted)")
        out = replace(pattern: #"\b[A-Za-z0-9_+/=-]{24,}={0,2}\b"#, in: out, with: "(token)")
        out = out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return capped(out, limit: limit)
    }

    private static func capped(_ text: String, limit: Int) -> String {
        let limit = max(0, limit)
        guard limit > 0 else { return "" }
        guard text.count > limit else { return text }
        return String(text.prefix(max(0, limit - 1))) + "…"
    }

    private static let urlPattern = try? NSRegularExpression(pattern: #"(?i)\b[a-z][a-z0-9+.-]*://[^\s<>"'\])]+"#)
    private static let emailOrSchemeHost = try? NSRegularExpression(pattern: #"(?i)^([a-z][a-z0-9+.-]*)://(?:[^@/\s]*@)?(\[[^\]]+\]|[^/\s?#:]+)"#)

    private static func replaceURLs(in text: String) -> String {
        guard let pattern = urlPattern, let fallback = emailOrSchemeHost else { return text }
        let ns = text as NSString
        var out = ""
        var cursor = 0
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            var raw = ns.substring(with: match.range)
            while let last = raw.last, ".,;:!?".contains(last) { raw.removeLast() }
            let suffix = String(ns.substring(with: match.range).dropFirst(raw.count))
            if let url = URL(string: raw), let summary = sanitizeURL(url) {
                out += summary
            } else {
                let lower = raw.lowercased()
                if let match = fallback.firstMatch(in: lower, range: NSRange(location: 0, length: (lower as NSString).length)) {
                    let scheme = (lower as NSString).substring(with: match.range(at: 1))
                    let host = (lower as NSString).substring(with: match.range(at: 2))
                    out += "\(scheme)://\(host)"
                } else {
                    out += "(url)"
                }
            }
            out += suffix
            cursor = match.range.location + match.range.length
        }
        out += ns.substring(from: cursor)
        return out
    }

    private static func replace(pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    static var build: String { Recorder.build }
}
