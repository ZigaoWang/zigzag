import Foundation

/// The newest Safari, for the `Safari (Latest)` user agent choice (#719). Safari's version follows the macOS it ships
/// with (macOS 26.7.3 carries Safari 26.7), so the newest Safari is the newest release in Apple's public set for macOS.
///
/// Asked only when a site is set to that choice, then kept: a site set to another agent never makes a request. Any
/// failure returns nil, and the caller then sends the installed Safari, which is true whatever Apple's list says.
@MainActor
enum LatestSafari {
    /// Apple's public release set. The same list Software Update reads, served as JSON.
    static let source = URL(string: "https://gdmf.apple.com/v2/pmv")!

    /// How long an answer is kept. Apple posts releases every few weeks, so a day is current and costs one request.
    static let lifetime: TimeInterval = 24 * 60 * 60

    /// The newest Safari found on the last run, if it was within `lifetime`. Tests set their own.
    static var cached: (version: String, at: Date)?

    /// Only what `cached` is read through, so a test can move the clock.
    static var now: () -> Date = Date.init

    private static var inFlight: Task<String?, Never>?

    /// The newest Safari as "26.7", or nil when Apple's list can't be read. Never less than `installed`, since a Mac can
    /// run a newer Safari than the published set names (this Mac does).
    static func current(installed: String = WebKitSetup.safariVersion) async -> String? {
        let published: String?
        if let cached, now().timeIntervalSince(cached.at) < lifetime {
            published = cached.version
        } else {
            published = await resolveOnce()
        }
        let answer = newest(published ?? estimated(), installed)
        return answer.isEmpty ? nil : answer
    }

    /// The newest Safari known without any network: Apple's published version when it has been read and is fresh, else
    /// the year-based estimate. Nil when that is no newer than the installed Safari, so no choice is offered for a
    /// version the Mac already has.
    static func offline(installed: String = WebKitSetup.safariVersion) -> String {
        let known: String
        if let cached, now().timeIntervalSince(cached.at) < lifetime {
            known = cached.version
        } else {
            known = estimated()
        }
        let answer = newest(known, installed)
        return compare(answer, installed) > 0 ? answer : ""
    }

    /// The newest Safari estimated with no network at all, for when Apple's list can't be read (#719). macOS ships its
    /// new major in September, so this steps then rather than in January, which would claim a version eight months early.
    ///
    /// It reads the numbering Apple has used since macOS 26 (the year, less 2000). Before that the majors were 11 to 15,
    /// so the same arithmetic would name a Safari that never existed; it is only ever used as a fallback, behind the
    /// published list, and never below the installed Safari.
    nonisolated static func estimated(on date: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return "" }
        return "\(year - 2000 + (month >= 9 ? 1 : 0)).0"
    }

    /// One request at a time: choosing the choice in two places at once asks Apple once.
    private static func resolveOnce() async -> String? {
        let wait = inFlight ?? Task { await resolve() }
        inFlight = wait
        let resolved = await wait.value
        inFlight = nil
        return resolved
    }

    /// Apple's newest release, kept for `lifetime`. Nil when the list can't be read or names no release.
    private static func resolve() async -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        guard let (data, response) = try? await session.data(from: source),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let safari = safari(in: data) else { return nil }
        cached = (safari, now())
        return safari
    }

    /// The newest macOS in `PublicAssetSets` as Safari's version: 27.2.1 is Safari 27.2, 26.7.3 is Safari 26.7.
    /// `AssetSets` lists older builds of the same release, so only the public set is read.
    nonisolated static func safari(in data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sets = root["PublicAssetSets"] as? [String: Any],
              let releases = sets["macOS"] as? [[String: Any]] else { return nil }
        let versions = releases.compactMap { $0["ProductVersion"] as? String }.compactMap(safariVersion(fromMacOS:))
        return versions.max { compare($0, $1) < 0 }
    }

    /// macOS 26.7.3 to Safari 26.7: the first two parts, with the second defaulting to 0.
    nonisolated static func safariVersion(fromMacOS version: String) -> String? {
        let parts = version.split(separator: ".").map(String.init)
        guard let major = parts.first, Int(major) != nil else { return nil }
        return "\(major).\(parts.count > 1 ? parts[1] : "0")"
    }

    /// Newest wins. Compared as numbers, so 26.10 is newer than 26.7.
    nonisolated static func compare(_ left: String, _ right: String) -> Int {
        let a = left.split(separator: ".").compactMap { Int($0) }
        let b = right.split(separator: ".").compactMap { Int($0) }
        for index in 0..<max(a.count, b.count) {
            let (x, y) = (index < a.count ? a[index] : 0, index < b.count ? b[index] : 0)
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    /// The newer of the two, as two parts; empty when neither is a version.
    nonisolated static func newest(_ one: String, _ other: String) -> String {
        let a = safariVersion(fromMacOS: one)
        let b = safariVersion(fromMacOS: other)
        switch (a, b) {
        case let (a?, b?): return compare(a, b) < 0 ? b : a
        case let (a?, nil): return a
        case let (nil, b?): return b
        case (nil, nil): return ""
        }
    }
}
