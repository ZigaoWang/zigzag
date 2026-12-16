import Foundation

/// The registrable domain of a host ("netflix.com" for www.netflix.com, "bbc.co.uk" for news.bbc.co.uk, and
/// "alice.github.io" for alice.github.io, which is someone else's site from bob.github.io), from the Public
/// Suffix List that every browser uses. Used to offer a password across one site's subdomains, never further.
nonisolated enum PublicSuffix {
    private struct Rules: Sendable {
        var exact: Set<String> = []
        var wildcard: Set<String> = []
        var exception: Set<String> = []
    }

    private static let rules: Rules = {
        var rules = Rules()
        guard let url = Bundle.main.url(forResource: "public_suffix_list", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return rules }
        for line in text.split(whereSeparator: \.isNewline) {
            let rule = line.trimmingCharacters(in: .whitespaces)
                .precomposedStringWithCanonicalMapping.lowercased()
            if rule.isEmpty || rule.hasPrefix("//") { continue }
            if rule.hasPrefix("!") { rules.exception.insert(String(rule.dropFirst())) }
            else if rule.hasPrefix("*.") { rules.wildcard.insert(String(rule.dropFirst(2))) }
            else { rules.exact.insert(rule) }
        }
        return rules
    }()

    /// Whether the list is there; without it nothing is shared across subdomains.
    static var isLoaded: Bool { !rules.exact.isEmpty }

    /// The registrable domain, or nil when there isn't a safe answer: an IP address, a bare public suffix, a
    /// malformed punycode label, or no list. International labels are matched in Unicode: a punycode label ("xn--…")
    /// is decoded here, so callers never need to stand in for one. The result keeps the labels in the host's own spelling.
    static func registrableDomain(_ host: String) -> String? {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard isLoaded, !host.isEmpty, !host.contains(":"), host.contains("."),
              host.rangeOfCharacter(from: CharacterSet(charactersIn: "0123456789.").inverted) != nil else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: true).map(String.init)
        // The list spells international names in Unicode; punycode labels are decoded to match it.
        var folded: [String] = []
        for label in labels {
            guard label.hasPrefix("xn--") else { folded.append(label.precomposedStringWithCanonicalMapping); continue }
            // A label that doesn't decode to an international name has no safe answer.
            guard let decoded = Punycode.decode(String(label.dropFirst(4))), !decoded.contains("."),
                  !decoded.allSatisfy(\.isASCII) else { return nil }
            folded.append(decoded.lowercased().precomposedStringWithCanonicalMapping)
        }
        // The common three-label host (www.example.com, docs.example.org) avoids joined candidates.
        if folded.count == 3 {
            let last = folded[2]
            let lastTwo = folded[1] + "." + folded[2]
            let joined = folded[0] + "." + lastTwo
            // Joined from the labels, as below: a host with an empty label ("a..co.uk") has three labels too.
            if rules.exception.contains(joined) { return labels.joined(separator: ".") }
            if rules.exact.contains(joined) { return nil }
            if rules.wildcard.contains(lastTwo) { return nil }
            if rules.exception.contains(lastTwo) { return labels[1...2].joined(separator: ".") }
            if rules.exact.contains(lastTwo) { return labels.joined(separator: ".") }
            if rules.wildcard.contains(last) { return labels.joined(separator: ".") }
            if rules.exception.contains(last) { return labels[2] }
            return labels[1...2].joined(separator: ".")
        }
        // The longest rule that matches; an exception rule cuts one label off its own length.
        var suffixLength = 1
        for i in 0..<folded.count {
            let candidate = folded[i...].joined(separator: ".")
            let length = folded.count - i
            if rules.exception.contains(candidate) { suffixLength = length - 1; break }
            if rules.exact.contains(candidate) { suffixLength = max(suffixLength, length) }
            if i + 1 < folded.count, rules.wildcard.contains(folded[(i + 1)...].joined(separator: ".")) { suffixLength = max(suffixLength, length) }
        }
        guard labels.count > suffixLength else { return nil }
        return labels.suffix(suffixLength + 1).joined(separator: ".")
    }
}

/// Punycode (RFC 3492), only as far as the Public Suffix List needs it: decoding an international label so its
/// Unicode spelling can be matched against the list.
nonisolated private enum Punycode {
    private static let base = 36, tMin = 1, tMax = 26, skew = 38, initialBias = 72

    static func decode(_ input: String) -> String? {
        let scalars = Array(input.unicodeScalars)
        guard !scalars.isEmpty, scalars.allSatisfy({ $0.isASCII }) else { return nil }
        var output: [Unicode.Scalar] = []
        var index = 0
        if let delimiter = scalars.lastIndex(of: "-") {
            output.append(contentsOf: scalars[..<delimiter])
            index = delimiter + 1
        }
        var n = 128, i = 0
        var bias = initialBias
        while index < scalars.count {
            let oldI = i
            var w = 1
            var k = base
            while true {
                guard index < scalars.count, let digit = digit(scalars[index]) else { return nil }
                index += 1
                guard digit <= (Int.max - i) / w else { return nil }
                i += digit * w
                let threshold = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                if digit < threshold { break }
                guard w <= Int.max / (base - threshold) else { return nil }
                w *= base - threshold
                k += base
            }
            let count = output.count + 1
            let delta = i - oldI
            guard delta <= Int.max / 2 else { return nil }
            bias = adapt(delta, count, oldI == 0)
            guard i / count <= Int.max - n else { return nil }
            n += i / count
            i %= count
            guard let scalar = Unicode.Scalar(n), scalar != "." else { return nil }
            output.insert(scalar, at: i)
            i += 1
        }
        guard !output.isEmpty else { return nil }
        var decoded = ""
        for scalar in output { decoded.unicodeScalars.append(scalar) }
        return decoded
    }

    private static func adapt(_ delta: Int, _ numPoints: Int, _ firstTime: Bool) -> Int {
        var delta = firstTime ? delta / 700 : delta / 2
        delta += delta / numPoints
        var k = 0
        while delta > ((base - tMin) * tMax) / 2 {
            delta /= base - tMin
            k += base
        }
        return k + (base * delta) / (delta + skew)
    }

    private static func digit(_ scalar: Unicode.Scalar) -> Int? {
        switch scalar.value {
        case 48...57: return Int(scalar.value - 48 + 26)
        case 65...90: return Int(scalar.value - 65)
        case 97...122: return Int(scalar.value - 97)
        default: return nil
        }
    }
}
