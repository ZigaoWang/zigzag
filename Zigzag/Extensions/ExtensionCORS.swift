import Foundation

/// The Fetch standard's CORS rules, for an extension request Zigzag sends itself to a site the extension has no
/// access to: from Chrome's address, held to the site's answer as Chrome holds it (#1011).
nonisolated enum ExtensionCORS {
    /// Methods sent without asking first.
    static let simpleMethods: Set<String> = ["GET", "HEAD", "POST"]

    /// Headers the browser sets itself, never asked about.
    private static let ownHeaders: Set<String> = ["user-agent"]

    /// Whether a request header may go without asking first (CORS-safelisted).
    static func isSafelisted(_ name: String, _ value: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespaces)
        switch name.lowercased() {
        case "accept":
            return value.utf8.count <= 128 && !value.unicodeScalars.contains(where: unsafe)
        case "accept-language", "content-language":
            let allowed = CharacterSet(charactersIn: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz *,-.;=")
            return value.utf8.count <= 128 && value.unicodeScalars.allSatisfy(allowed.contains)
        case "content-type":
            guard value.utf8.count <= 128, !value.unicodeScalars.contains(where: unsafe) else { return false }
            let essence = value.split(separator: ";", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            return ["application/x-www-form-urlencoded", "multipart/form-data", "text/plain"].contains(essence)
        default:
            return false
        }
    }

    /// Bytes the standard calls CORS-unsafe in a safelisted header's value.
    private static func unsafe(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value < 0x20 && scalar != "\t") || scalar.value == 0x7F || "\"():<>?@[\\]{}".unicodeScalars.contains(scalar)
    }

    /// The header names a preflight asks about: lowercased, sorted, once each.
    static func unsafeHeaderNames(_ headers: [[String]]) -> [String] {
        Set(headers.filter { $0.count == 2 && !ownHeaders.contains($0[0].lowercased()) && !isSafelisted($0[0], $0[1]) }
            .map { $0[0].lowercased() }).sorted()
    }

    /// Whether the request needs a preflight before it's sent.
    static func needsPreflight(method: String, headers: [[String]]) -> Bool {
        !simpleMethods.contains(method.uppercased()) || !unsafeHeaderNames(headers).isEmpty
    }

    /// Whether an answer lets `origin` read it. With cookies, only the exact origin and an explicit yes to credentials.
    static func allows(_ response: HTTPURLResponse, origin: String, credentialed: Bool) -> Bool {
        let allowed = response.value(forHTTPHeaderField: "Access-Control-Allow-Origin")?.trimmingCharacters(in: .whitespaces)
        if credentialed {
            return allowed == origin && response.value(forHTTPHeaderField: "Access-Control-Allow-Credentials")?.trimmingCharacters(in: .whitespaces) == "true"
        }
        return allowed == "*" || allowed == origin
    }

    /// Whether a preflight's answer allows the request: an ok status, the origin, the method and every header asked about.
    static func preflightAllows(_ response: HTTPURLResponse, origin: String, credentialed: Bool, method: String, headers: [[String]]) -> Bool {
        guard (200...299).contains(response.statusCode), allows(response, origin: origin, credentialed: credentialed) else { return false }
        let methods = list(response.value(forHTTPHeaderField: "Access-Control-Allow-Methods"))
        let method = method.uppercased()
        guard simpleMethods.contains(method) || methods.contains(method) || (!credentialed && methods.contains("*")) else { return false }
        let names = Set(list(response.value(forHTTPHeaderField: "Access-Control-Allow-Headers")).map { $0.lowercased() })
        return unsafeHeaderNames(headers).allSatisfy { name in
            names.contains(name) || (!credentialed && names.contains("*") && name != "authorization")
        }
    }

    /// The answer's headers a page may read: the safelisted ones and those it exposes.
    static func exposed(_ headers: [[String]], response: HTTPURLResponse, credentialed: Bool) -> [[String]] {
        let listed = Set(list(response.value(forHTTPHeaderField: "Access-Control-Expose-Headers")).map { $0.lowercased() })
        if !credentialed, listed.contains("*") { return headers }
        let safelisted: Set = ["cache-control", "content-language", "content-length", "content-type", "expires", "last-modified", "pragma"]
        return headers.filter { safelisted.contains($0[0]) || listed.contains($0[0]) }
    }

    /// Cookies a cross-site request carries, as in Chrome: secure ones not kept to their own site by SameSite.
    static func crossSite(_ cookies: [HTTPCookie]) -> [HTTPCookie] {
        cookies.filter { $0.isSecure && ![.sameSiteLax, .sameSiteStrict].contains($0.sameSitePolicy) }
    }

    private static func list(_ value: String?) -> [String] {
        (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
