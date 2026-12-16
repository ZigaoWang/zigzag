import Foundation
import Network

/// One host, parsed once, for the loopback decisions the app shares.
///
/// A host is loopback when it names `localhost` (or a name under it), an address in `127.0.0.0/8`, the IPv6 loopback
/// `::1`, or an IPv4 address written in IPv6: mapped (`::ffff:127.0.0.1`) or the legacy compatible form. Brackets
/// around IPv6, an IPv6 zone, and one trailing dot on a name are accepted. Everything else, including an invalid IPv4
/// such as `127.0.0.999` and a name that merely starts like an address (`127.0.0.1.example.com`), is not loopback.
nonisolated struct LocalAddress: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case ipv4([UInt8])
        case ipv6([UInt8])
        case name(String)
    }

    let kind: Kind
    /// The host as these rules spell it: lowercased, without brackets, zone or a trailing dot.
    let host: String

    var isLoopback: Bool {
        switch kind {
        case .ipv4(let bytes):
            return bytes.count == 4 && bytes[0] == 127
        case .ipv6(let bytes):
            guard bytes.count == 16 else { return false }
            if bytes[0..<15].allSatisfy({ $0 == 0 }), bytes[15] == 1 { return true }
            // IPv4-mapped `::ffff:a.b.c.d`, and the legacy IPv4-compatible `::a.b.c.d`.
            if bytes[0..<10].allSatisfy({ $0 == 0 }), bytes[10] == 0xff, bytes[11] == 0xff { return bytes[12] == 127 }
            if bytes[0..<12].allSatisfy({ $0 == 0 }) { return bytes[12] == 127 }
            return false
        case .name(let name):
            return name.split(separator: ".", omittingEmptySubsequences: false).last.map(String.init) == "localhost"
        }
    }

    init?(_ raw: String) {
        guard !raw.isEmpty, raw.allSatisfy({ !$0.isWhitespace }) else { return nil }
        var text = raw.lowercased()
        if text.hasPrefix("[") || text.hasSuffix("]") {
            guard text.hasPrefix("["), text.hasSuffix("]"), text.count > 2 else { return nil }
            let inner = String(text.dropFirst().dropLast())
            guard inner.contains(":"), let bare = Self.withoutZone(inner), let bytes = Self.ipv6Bytes(bare) else { return nil }
            kind = .ipv6(bytes)
            host = bare
            return
        }
        if !text.contains(":"), text.hasSuffix(".") { text.removeLast() }
        guard !text.isEmpty, !text.contains("["), !text.contains("]"), !text.contains("/") else { return nil }
        if text.contains(":") {
            guard let bare = Self.withoutZone(text), let bytes = Self.ipv6Bytes(bare) else { return nil }
            kind = .ipv6(bytes)
            host = bare
            return
        }
        if text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) {
            guard let bytes = Self.ipv4Bytes(text) else { return nil }
            kind = .ipv4(bytes)
            host = text
            return
        }
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty, labels.allSatisfy(Self.validLabel) else { return nil }
        kind = .name(text)
        host = text
    }

    /// The port a scheme uses when none is given: 80 for http/ws and PROXY, 443 for https/wss, 1080 for SOCKS.
    static func defaultPort(for scheme: String?) -> Int? {
        switch scheme?.lowercased() {
        case "http", "ws", "proxy": 80
        case "https", "wss": 443
        case "socks", "socks4", "socks5": 1080
        default: nil
        }
    }

    // Underscores too, as dev names like my_app.localhost have them.
    private static func validLabel(_ label: Substring) -> Bool {
        !label.isEmpty && label.count <= 63 && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    private static func ipv4Bytes(_ text: String) -> [UInt8]? {
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count == 4 else { return nil }
        var bytes: [UInt8] = []
        for label in labels {
            guard !label.isEmpty, label.count <= 3, label.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = UInt8(label) else { return nil }
            bytes.append(value)
        }
        return bytes
    }

    private static func withoutZone(_ text: String) -> String? {
        guard let percent = text.firstIndex(of: "%") else { return text }
        guard percent > text.startIndex else { return nil }
        let zone = text[text.index(after: percent)...]
        guard !zone.isEmpty,
              zone.allSatisfy({ $0.isASCII && !$0.isWhitespace && $0 != "%" && $0 != "[" && $0 != "]" && $0 != "/" }) else { return nil }
        return String(text[..<percent])
    }

    private static func ipv6Bytes(_ text: String) -> [UInt8]? {
        guard let address = IPv6Address(text) else { return nil }
        let bytes = Array(address.rawValue)
        return bytes.count == 16 ? bytes : nil
    }
}

/// The one registry and predicate every loopback caller uses, and the same rule written for the two scripts that
/// decide in a page or an extension before calling back into Zigzag.
nonisolated enum Loopback {
    /// What WebKit's proxy bypass list can name. WebKit matches whole domains, not address ranges; the parsed
    /// `LocalAddress` answers the rest of 127/8 wherever the decision is Zigzag's own.
    static let excludedDomains = ["localhost", "127.0.0.1", "::1"]

    static func address(_ host: String) -> LocalAddress? { LocalAddress(host) }
    static func isLoopback(host: String) -> Bool { LocalAddress(host)?.isLoopback ?? false }

    static func isLoopback(_ url: URL) -> Bool {
        guard let host = url.host(percentEncoded: false) else { return false }
        return isLoopback(host: host)
    }

    static func defaultPort(for scheme: String?) -> Int? { LocalAddress.defaultPort(for: scheme) }

    /// The host part of the loopback rule, in JavaScript. The gateway wrappers add the http/ws scheme check.
    static let jsSource = #"""
    var __zigzagLoopback6 = (text) => {
      let host = text;
      const percent = host.indexOf('%');
      if (percent === 0) return false;
      if (percent > 0) {
        const zone = host.slice(percent + 1);
        if (!zone || zone.includes('%') || zone.includes('[') || zone.includes(']') || zone.includes('/') || /\s/.test(zone)) return false;
        host = host.slice(0, percent);
      }
      const part = (value, allowIPv4) => {
        if (value === '') return [];
        const pieces = value.split(':');
        const groups = [];
        for (let i = 0; i < pieces.length; i++) {
          const piece = pieces[i];
          if (allowIPv4 && i === pieces.length - 1 && piece.includes('.')) {
            const octets = piece.split('.');
            if (octets.length !== 4 || !octets.every((octet) => /^[0-9]{1,3}$/.test(octet) && Number(octet) <= 255)) return null;
            groups.push((Number(octets[0]) << 8) | Number(octets[1]));
            groups.push((Number(octets[2]) << 8) | Number(octets[3]));
          } else if (/^[0-9a-f]{1,4}$/.test(piece)) {
            groups.push(parseInt(piece, 16));
          } else return null;
        }
        return groups;
      };
      const compression = host.indexOf('::');
      let groups;
      if (compression >= 0) {
        if (host.indexOf('::', compression + 2) >= 0) return null;
        const left = part(host.slice(0, compression), false);
        const right = part(host.slice(compression + 2), true);
        if (!left || !right) return null;
        const missing = 8 - left.length - right.length;
        if (missing < 1) return null;
        groups = left.concat(Array(missing).fill(0), right);
      } else {
        groups = part(host, true);
        if (!groups || groups.length !== 8) return null;
      }
      if (groups.slice(0, 7).every((group) => group === 0) && groups[7] === 1) return true;
      if (groups[0] === 0 && groups[1] === 0 && groups[2] === 0 && groups[3] === 0 && groups[4] === 0
          && groups[5] === 0xffff && (groups[6] >> 8) === 127) return true;
      if (groups[0] === 0 && groups[1] === 0 && groups[2] === 0 && groups[3] === 0 && groups[4] === 0
          && groups[5] === 0 && (groups[6] >> 8) === 127) return true;
      return false;
    };
    var __zigzagLoopbackHost = (host) => {
      if (typeof host !== 'string') return false;
      let text = host.toLowerCase();
      if (!text) return false;
      if (text.startsWith('[') || text.endsWith(']')) {
        if (!(text.startsWith('[') && text.endsWith(']')) || text.length < 3) return false;
        const inner = text.slice(1, -1);
        if (!inner.includes(':')) return false;
        return __zigzagLoopback6(inner) === true;
      }
      if (!text.includes(':') && text.endsWith('.')) text = text.slice(0, -1);
      if (!text) return false;
      if (text.includes(':')) return __zigzagLoopback6(text) === true;
      const numeric = text.split('.');
      if (numeric.every((part) => /^[0-9]{1,3}$/.test(part) && Number(part) <= 255)) {
        return numeric.length === 4 && numeric[0] === '127';
      }
      if (!text.split('.').every((label) => /^[a-z0-9_-]{1,63}$/.test(label))) return false;
      return text === 'localhost' || text.endsWith('.localhost');
    };
    """#
}
