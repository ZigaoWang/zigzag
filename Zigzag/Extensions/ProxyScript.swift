import Darwin
import Foundation
import JavaScriptCore

/// One way to reach a site, as a PAC script names it.
nonisolated enum ProxyHop: Hashable, Sendable {
    case direct
    case http(host: String, port: Int)
    case https(host: String, port: Int)
    case socks4(host: String, port: Int)
    case socks5(host: String, port: Int)

    /// The proxy as host:port; nil for direct.
    var server: (host: String, port: Int)? {
        switch self {
        case .direct: nil
        case .http(let host, let port), .https(let host, let port), .socks4(let host, let port), .socks5(let host, let port): (host, port)
        }
    }
}

/// What Chrome reports through `proxy.onProxyError`.
nonisolated struct ProxyFailure: Error, Equatable, Sendable {
    var error: String
    var details: String
    var fatal: Bool

    static func script(_ details: String) -> ProxyFailure { ProxyFailure(error: "net::ERR_PAC_SCRIPT_FAILED", details: details, fatal: false) }
}

/// A proxy auto-config script, run in its own JavaScriptCore context on its own queue, never the main thread.
/// Answers are kept for a minute per address. JavaScript running over 2 seconds is stopped and counts as a script
/// error; a name lookup gets 1 second of its own and is then null.
nonisolated final class ProxyScript: @unchecked Sendable {
    static let timeLimit: Double = 2
    static let cacheLifetime: TimeInterval = 60
    static let lookupLimit: Double = 1
    /// How long one call may take once started, lookups included.
    static let runLimit: Double = 10
    /// How long a call may wait for the ones before it.
    static let waitLimit: Double = 30

    private let source: String
    private let queue = DispatchQueue(label: "zigzag-proxy-script", qos: .userInitiated)
    /// Used only on `queue`.
    private var context: JSContext?
    private var function: JSValue?
    /// Why the script didn't load, kept so a broken script isn't run again for every address.
    private var broken: ProxyFailure?
    private let lock = NSLock()
    private var cache: [String: (hops: [ProxyHop], until: Date)] = [:]
    /// Looks up a name: host and address family to numeric addresses.
    private let resolver: @Sendable (String, Int32) -> [String]

    init(source: String, resolver: @escaping @Sendable (String, Int32) -> [String] = { ProxyScript.addresses(of: $0, family: $1) }) {
        self.source = source
        self.resolver = resolver
    }

    /// Checks the script compiles and defines FindProxyForURL; nil when it does.
    func check() async -> ProxyFailure? {
        (await run { self.prepare() }) ?? .script("The PAC script didn't load in time")
    }

    /// The hops for an address, in order, from cache or a run of the script.
    func hops(url: String, host: String) async -> Result<[ProxyHop], ProxyFailure> {
        let key = url + " " + host
        if let cached = cached(key) { return .success(cached) }
        let result: Result<[ProxyHop], ProxyFailure> = await run {
            if let failure = self.prepare() { return .failure(failure) }
            return self.call(url: url, host: host)
        } ?? .failure(.script("FindProxyForURL() didn't answer in time"))
        if case .success(let hops) = result {
            lock.withLock {
                if cache.count > 2_000 { cache.removeAll() }
                cache[key] = (hops, Date().addingTimeInterval(Self.cacheLifetime))
            }
        }
        return result
    }

    /// A kept answer for an address, without running the script.
    func cachedHops(url: String, host: String) -> [ProxyHop]? { cached(url + " " + host) }

    private func cached(_ key: String) -> [ProxyHop]? {
        lock.withLock {
            guard let entry = cache[key], entry.until > Date() else { return nil }
            return entry.hops
        }
    }

    /// Runs `work` on the script's queue; nil when it runs over `runLimit` once started, or waits over `waitLimit`.
    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T? {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let once = ProxyOnce()
            queue.async {
                // Given up on while waiting: not run at all.
                guard !once.isClaimed else { return }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.runLimit) {
                    if once.claim() { continuation.resume(returning: nil) }
                }
                let value = work()
                if once.claim() { continuation.resume(returning: value) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.waitLimit) {
                if once.claim() { continuation.resume(returning: nil) }
            }
        }
    }

    // MARK: On the script's queue

    private func prepare() -> ProxyFailure? {
        if function != nil { return nil }
        if let broken { return broken }
        guard let context = JSContext() else { return .script("Couldn't start a JavaScript context") }
        Self.limit(context)
        Self.addHelpers(to: context) { [weak self] host, family in self?.lookup(host, family: family) ?? [] }
        context.evaluateScript(Self.helpers)
        context.exception = nil
        context.evaluateScript(source)
        if let exception = context.exception {
            broken = .script(Self.describe(exception))
            return broken
        }
        guard let function = context.objectForKeyedSubscript("FindProxyForURL"), !function.isUndefined, function.isObject else {
            broken = .script("FindProxyForURL() is undefined")
            return broken
        }
        self.context = context
        self.function = function
        return nil
    }

    private func call(url: String, host: String) -> Result<[ProxyHop], ProxyFailure> {
        guard let context, let function else { return .failure(.script("FindProxyForURL() is undefined")) }
        context.exception = nil
        let answer = function.call(withArguments: [url, host])
        if let exception = context.exception {
            context.exception = nil
            // A run stopped at its time limit leaves the context unusable: the next call makes a new one.
            if exception.toString()?.contains("JavaScript execution terminated") == true { self.context = nil; self.function = nil }
            return .failure(.script(Self.describe(exception)))
        }
        guard let answer, answer.isString, let text = answer.toString() else { return .failure(.script("FindProxyForURL() did not return a string.")) }
        return .success(Self.parse(text))
    }

    private static func describe(_ exception: JSValue) -> String {
        let line = exception.objectForKeyedSubscript("line").flatMap { $0.isUndefined ? nil : $0.toInt32() } ?? 0
        return "line: \(line): Uncaught \(exception.toString() ?? "error")"
    }

    // MARK: Reading the answer

    /// "PROXY a:1; SOCKS5 b:2; DIRECT" as hops. Entries it can't read are skipped; none readable is DIRECT, as in Chrome.
    static func parse(_ answer: String) -> [ProxyHop] {
        var hops: [ProxyHop] = []
        for entry in answer.split(separator: ";") {
            let words = entry.split(whereSeparator: \.isWhitespace)
            guard let kind = words.first?.uppercased() else { continue }
            if kind == "DIRECT", words.count == 1 { hops.append(.direct); continue }
            guard words.count == 2 else { continue }
            let defaultPort = ["PROXY": 80, "HTTP": 80, "HTTPS": 443, "SOCKS": 1080, "SOCKS4": 1080, "SOCKS5": 1080][kind]
            guard let defaultPort, let (host, port) = hostPort(String(words[1]), defaultPort: defaultPort) else { continue }
            switch kind {
            case "PROXY", "HTTP": hops.append(.http(host: host, port: port))
            case "HTTPS": hops.append(.https(host: host, port: port))
            case "SOCKS", "SOCKS4": hops.append(.socks4(host: host, port: port))
            default: hops.append(.socks5(host: host, port: port))
            }
        }
        var seen = Set<ProxyHop>()
        hops = hops.filter { seen.insert($0).inserted }
        return hops.isEmpty ? [.direct] : hops
    }

    /// "host:port", "[v6]:port" or a bare host.
    static func hostPort(_ text: String, defaultPort: Int) -> (String, Int)? {
        var host = Substring(text), port = defaultPort
        if host.hasPrefix("[") {
            guard let end = host.firstIndex(of: "]") else { return nil }
            let rest = host[host.index(after: end)...]
            host = host[host.index(after: host.startIndex)..<end]
            if rest.hasPrefix(":") { guard let given = Int(rest.dropFirst()) else { return nil }; port = given } else if !rest.isEmpty { return nil }
        } else if let colon = host.lastIndex(of: ":"), host.firstIndex(of: ":") == colon {
            guard let given = Int(host[host.index(after: colon)...]) else { return nil }
            port = given
            host = host[..<colon]
        }
        guard !host.isEmpty, (1...65_535).contains(port) else { return nil }
        return (String(host), port)
    }

    // MARK: The script's environment

    private typealias Terminate = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?) -> Bool
    private typealias SetTimeLimit = @convention(c) (OpaquePointer?, Double, Terminate?, UnsafeMutableRawPointer?) -> Void
    /// JavaScriptCore's watchdog; not in the public headers, so looked up and skipped when absent.
    private static let setTimeLimit: SetTimeLimit? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit")
        .map { unsafeBitCast($0, to: SetTimeLimit.self) }

    private static func limit(_ context: JSContext) {
        guard let setTimeLimit, let global = context.jsGlobalContextRef else { return }
        setTimeLimit(JSContextGetGroup(global), timeLimit, { _, _ in true }, nil)
    }

    // MARK: Name lookups

    private let lookups = NSLock()
    private var looked: [String: (found: [String], until: Date)] = [:]

    /// The resolver's answer, waited for at most `lookupLimit` off the script's queue; kept a minute, a failure 10 seconds.
    private func lookup(_ host: String, family: Int32) -> [String] {
        let key = "\(family) \(host.lowercased())"
        if let kept = lookups.withLock({ looked[key] }), kept.until > Date() { return kept.found }
        let answer = ProxyBox<[String]>()
        let done = DispatchSemaphore(value: 0)
        let resolver = resolver
        DispatchQueue.global(qos: .userInitiated).async {
            _ = answer.set(resolver(host, family))
            done.signal()
        }
        let found = done.wait(timeout: .now() + Self.lookupLimit) == .success ? answer.value ?? [] : []
        lookups.withLock {
            if looked.count > 500 { looked.removeAll() }
            looked[key] = (found, Date().addingTimeInterval(found.isEmpty ? 10 : 60))
        }
        return found
    }

    private static func addHelpers(to context: JSContext, resolver: @escaping (String, Int32) -> [String]) {
        let resolve: @convention(block) (String) -> Any = { host in resolver(host, AF_INET).first ?? NSNull() }
        let resolveEx: @convention(block) (String) -> Any = { host in
            let found = resolver(host, AF_UNSPEC)
            return found.isEmpty ? "" : found.joined(separator: ";")
        }
        let myAddress: @convention(block) () -> String = { localAddresses(v6: false).first ?? "127.0.0.1" }
        let myAddressEx: @convention(block) () -> String = { (localAddresses(v6: false) + localAddresses(v6: true)).joined(separator: ";") }
        let alert: @convention(block) (Any) -> Void = { _ in }
        context.setObject(resolve, forKeyedSubscript: "dnsResolve" as NSString)
        context.setObject(resolveEx, forKeyedSubscript: "dnsResolveEx" as NSString)
        context.setObject(myAddress, forKeyedSubscript: "myIpAddress" as NSString)
        context.setObject(myAddressEx, forKeyedSubscript: "myIpAddressEx" as NSString)
        context.setObject(alert, forKeyedSubscript: "alert" as NSString)
    }

    static func addresses(of host: String, family: Int32) -> [String] {
        var hints = addrinfo()
        hints.ai_family = family
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return [] }
        defer { freeaddrinfo(first) }
        var found: [String] = []
        for entry in sequence(first: first, next: { $0.pointee.ai_next }) {
            if let address = numeric(entry.pointee.ai_addr, length: entry.pointee.ai_addrlen), !found.contains(address) { found.append(address) }
        }
        return found
    }

    private static func localAddresses(v6: Bool) -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(first) }
        var found: [String] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let address = entry.pointee.ifa_addr,
                  Int32(address.pointee.sa_family) == (v6 ? AF_INET6 : AF_INET) else { continue }
            if let text = numeric(address, length: socklen_t(address.pointee.sa_len)), !text.hasPrefix("fe80"), !found.contains(text) { found.append(text) }
        }
        return found
    }

    private static func numeric(_ address: UnsafeMutablePointer<sockaddr>?, length: socklen_t) -> String? {
        guard let address else { return nil }
        var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, length, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return String(cString: name).components(separatedBy: "%").first
    }

    /// The standard PAC functions written in JavaScript, as Chrome and Firefox define them.
    static let helpers = #"""
    function dnsDomainIs(host, domain) {
      return host.length >= domain.length && host.substring(host.length - domain.length) == domain;
    }
    function dnsDomainLevels(host) { return host.split('.').length - 1; }
    function convert_addr(ipchars) {
      var bytes = ipchars.split('.');
      return ((bytes[0] & 0xff) << 24) | ((bytes[1] & 0xff) << 16) | ((bytes[2] & 0xff) << 8) | (bytes[3] & 0xff);
    }
    function isInNet(ipaddr, pattern, maskstr) {
      var test = /^(\d{1,4})\.(\d{1,4})\.(\d{1,4})\.(\d{1,4})$/.exec(ipaddr);
      if (test == null) {
        ipaddr = dnsResolve(ipaddr);
        if (ipaddr == null) return false;
      } else if (test[1] > 255 || test[2] > 255 || test[3] > 255 || test[4] > 255) {
        return false;
      }
      var host = convert_addr(ipaddr), pat = convert_addr(pattern), mask = convert_addr(maskstr);
      return (host & mask) == (pat & mask);
    }
    function isPlainHostName(host) { return host.search('\\.') == -1; }
    function isResolvable(host) { return dnsResolve(host) != null; }
    function isResolvableEx(host) { return dnsResolveEx(host) != ''; }
    function localHostOrDomainIs(host, hostdom) { return host == hostdom || hostdom.lastIndexOf(host + '.', 0) == 0; }
    function shExpMatch(url, pattern) {
      pattern = pattern.replace(/\./g, '\\.').replace(/\*/g, '.*').replace(/\?/g, '.');
      return new RegExp('^' + pattern + '$').test(url);
    }
    var wdays = {SUN: 0, MON: 1, TUE: 2, WED: 3, THU: 4, FRI: 5, SAT: 6};
    var months = {JAN: 0, FEB: 1, MAR: 2, APR: 3, MAY: 4, JUN: 5, JUL: 6, AUG: 7, SEP: 8, OCT: 9, NOV: 10, DEC: 11};
    function weekdayRange() {
      function getDay(weekday) { return weekday in wdays ? wdays[weekday] : -1; }
      var date = new Date(), argc = arguments.length, wday;
      if (argc < 1) return false;
      if (arguments[argc - 1] == 'GMT') { argc--; wday = date.getUTCDay(); } else { wday = date.getDay(); }
      var wd1 = getDay(arguments[0]), wd2 = argc == 2 ? getDay(arguments[1]) : wd1;
      if (wd1 == -1 || wd2 == -1) return false;
      return wd1 <= wd2 ? (wd1 <= wday && wday <= wd2) : (wd2 >= wday || wday >= wd1);
    }
    function dateRange() {
      function getMonth(name) { return name in months ? months[name] : -1; }
      var date = new Date(), argc = arguments.length;
      if (argc < 1) return false;
      var isGMT = arguments[argc - 1] == 'GMT';
      if (isGMT) argc--;
      if (argc == 1) {
        var tmp = parseInt(arguments[0]);
        if (isNaN(tmp)) return (isGMT ? date.getUTCMonth() : date.getMonth()) == getMonth(arguments[0]);
        if (tmp < 32) return (isGMT ? date.getUTCDate() : date.getDate()) == tmp;
        return (isGMT ? date.getUTCFullYear() : date.getFullYear()) == tmp;
      }
      var year = date.getFullYear();
      var date1 = new Date(year, 0, 1, 0, 0, 0), date2 = new Date(year, 11, 31, 23, 59, 59);
      var adjustMonth = false;
      for (var i = 0; i < (argc >> 1); i++) {
        var tmp = parseInt(arguments[i]);
        if (isNaN(tmp)) date1.setMonth(getMonth(arguments[i]));
        else if (tmp < 32) { adjustMonth = argc <= 2; date1.setDate(tmp); }
        else date1.setFullYear(tmp);
      }
      for (var i = (argc >> 1); i < argc; i++) {
        var tmp = parseInt(arguments[i]);
        if (isNaN(tmp)) date2.setMonth(getMonth(arguments[i]));
        else if (tmp < 32) date2.setDate(tmp);
        else date2.setFullYear(tmp);
      }
      if (adjustMonth) { date1.setMonth(date.getMonth()); date2.setMonth(date.getMonth()); }
      if (isGMT) {
        var now = date;
        now.setFullYear(date.getUTCFullYear()); now.setMonth(date.getUTCMonth()); now.setDate(date.getUTCDate());
        now.setHours(date.getUTCHours()); now.setMinutes(date.getUTCMinutes()); now.setSeconds(date.getUTCSeconds());
        date = now;
      }
      return date1 <= date2 ? (date1 <= date && date <= date2) : (date2 >= date || date >= date1);
    }
    function timeRange() {
      var argc = arguments.length, date = new Date(), isGMT = false;
      if (argc < 1) return false;
      if (arguments[argc - 1] == 'GMT') { isGMT = true; argc--; }
      var hour = isGMT ? date.getUTCHours() : date.getHours();
      var date1 = new Date(), date2 = new Date();
      if (argc == 1) return hour == arguments[0];
      if (argc == 2) return arguments[0] <= hour && hour <= arguments[1];
      switch (argc) {
      case 6:
        date1.setSeconds(arguments[2]);
        date2.setSeconds(arguments[5]);
      case 4:
        var middle = argc >> 1;
        date1.setHours(arguments[0]); date1.setMinutes(arguments[1]);
        date2.setHours(arguments[middle]); date2.setMinutes(arguments[middle + 1]);
        if (middle == 2) date2.setSeconds(59);
        break;
      default:
        throw 'timeRange: bad number of arguments';
      }
      if (isGMT) {
        date.setFullYear(date.getUTCFullYear()); date.setMonth(date.getUTCMonth()); date.setDate(date.getUTCDate());
        date.setHours(date.getUTCHours()); date.setMinutes(date.getUTCMinutes()); date.setSeconds(date.getUTCSeconds());
      }
      return date1 <= date2 ? (date1 <= date && date <= date2) : (date2 >= date || date >= date1);
    }
    """#
}

/// True for the first caller only.
nonisolated final class ProxyOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.withLock { done ? false : { done = true; return true }() } }
    var isClaimed: Bool { lock.withLock { done } }
}
