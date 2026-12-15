import Foundation
import Security

/// What the small app of an installed web app (`ZigzagWebApp`) and Zigzag agree on: the `zigzag-webapp:` link it sends
/// to ask for its window, and how it checks that the Zigzag it found is one it may hand that link to. Compiled into
/// both, so the tests cover the code the small app runs.
///
/// The small app, its Info.plist and Zigzag belong to the same person, so these checks are not a boundary between
/// users: the plist and the app are as writable as the person running them. They do make the launcher refuse a bundle
/// that isn't validly signed, or whose bundle id or recorded team doesn't match, which is hardening rather than a
/// boundary.
nonisolated enum WebAppLauncher {
    static let scheme = "zigzag-webapp"

    enum Action: String {
        case open, close
    }

    /// The link for `action` and `id`, with the id escaped into a single path part so nothing read from a changed
    /// Info.plist can add path segments, a query or a fragment.
    static func link(_ action: Action, id: String) -> URL? {
        guard !id.isEmpty, let escaped = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = action.rawValue
        parts.percentEncodedPath = "/" + escaped
        return parts.url
    }

    /// Whether `bundle` may be handed this app's links: a validly signed app whose bundle id is `identifier` and,
    /// when `team` is given, signed by that team. A host from before `ZigzagHostTeamIdentifier` existed has no team
    /// and is held to its signature and bundle id alone.
    static func isTrustedHost(_ bundle: URL, identifier: String, team: String?) -> Bool {
        guard !identifier.isEmpty, let host = Bundle(url: bundle), host.bundleIdentifier == identifier else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else { return false }
        var requirement: SecRequirement?
        if let team {
            guard !team.isEmpty, team.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                  SecRequirementCreateWithString("anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"" as CFString, [], &requirement) == errSecSuccess else { return false }
        }
        return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    /// The signing team of the app at `bundle`, when it has one. An ad-hoc signature has none.
    static func team(of bundle: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any] else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
