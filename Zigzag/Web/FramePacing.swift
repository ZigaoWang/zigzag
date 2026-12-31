import AppKit
import WebKit

/// Pages draw at the display's full rate (`FeatureFlags.ownDefaults`). One that can't keep up while it scrolls is held
/// near 60 fps, WebKit's and Safari's default, until its tab goes to another site (#394). On a 120 Hz display a heavy
/// page's rendering updates take longer than a frame, and WebKit's scrolling waits on them, so the page moves in an
/// uneven mix of 8, 17 and 25 ms steps; held near 60, scrolling keeps the display's rate on its own.
///
/// The page's pace is read from its animation frames, in Zigzag's own script world, only while it scrolls and for a
/// second after a click or key, when a page busy on its own (a playing video's) answers late (#687). WebKit reads
/// the setting when a page is made or shown, so a held page is hidden and shown again once scrolling stops, or at its
/// next page. Held sites are kept across launches; in Low Power Mode or on a hot Mac, pages start near 60 (#519).
/// Held, a page is measured again: one that draws fewer frames near 60 than at the full rate goes back to it (#602).
///
/// A page can draw at a fast display's full rate while its own tasks wait, so clicks are answered a second late with
/// no frame missed (#687, a 160 Hz display). So the page also says how late a task queued at each click or key runs;
/// two late answers of three hold it, and held, answers that are no quicker let it go, to be judged by its frames.
@MainActor
enum FramePacing {
    static let messageName = "zigzagFramePacing"

    /// Frame gaps in, whether to hold the page near 60 fps out. Once held, a page stays held until another site.
    struct Judge: Equatable {
        /// Frames are judged in windows at least this long, in ms of scrolling.
        static let window = 1000.0
        /// A window is slow when the page missed more than this share of the display's frames.
        static let slowShare = 0.25
        /// Of this many recent windows, `slowNeeded` slow ones hold the page.
        static let recent = 3
        static let slowNeeded = 2
        /// A gap this long is a pause or one long task, not the page's pace.
        static let pause = 100.0
        /// Held, a window is slower when the page draws under this share of what it drew at the full rate, or of 60.
        static let slowerShare = 0.9
        /// A click or key is answered late when a task queued as it came runs this many ms after it, or more.
        static let lateAnswer = 100.0
        /// Held, answers still take this share of what they took at the full rate, or more: holding didn't help.
        static let stillLateShare = 0.75

        /// What measuring a held page showed.
        enum Verdict: Equatable { case helps, slower }

        /// What the page was doing when it was held.
        enum Reason: String, Equatable, Codable { case scrolling, input, answers }

        private(set) var site: String?
        private(set) var held = false
        /// Why it was held, when it was held on this page.
        private(set) var reason: Reason?
        /// Missed shares of the last windows, oldest first.
        private(set) var windows: [Double] = []
        /// Windows judged on this site.
        private(set) var judged = 0
        /// Frames per second of the last windows at the full rate, oldest first.
        private(set) var fullRates: [Double] = []
        /// What the hold is measured against: the page's frames per second at the full rate, when it was measured.
        private(set) var fullRate: Double?
        /// Held: whether holding helps, once measured.
        private(set) var verdict: Verdict?
        /// Frames per second of the last windows held, oldest first.
        private(set) var heldRates: [Double] = []
        /// Held and then let go, as it scrolled slower held: not held again on this site.
        private(set) var released = false
        /// How late the last clicks and keys were answered at the full rate, in ms, oldest first.
        private(set) var answers: [Double] = []
        /// What the hold is measured against when it was held for late answers: how late they were, on average.
        private(set) var fullAnswer: Double?
        /// How late the last clicks and keys were answered held, in ms, oldest first.
        private(set) var heldAnswers: [Double] = []
        /// Held for late answers, it answered no quicker: answers hold it no more, its frames still may.
        private(set) var answersOff = false
        private var pending: [Double] = []
        /// The display interval `pending` was measured at: gaps from another display aren't mixed in.
        private var pendingInterval = 0.0

        init(site: String? = nil) { self.site = site }

        /// A page of `site` started: another site starts over. True when it's another site.
        mutating func visit(_ site: String) -> Bool {
            guard site != self.site else { return false }
            self = Judge(site: site)
            return true
        }

        /// Held before (a site held in an earlier launch), with what it drew at the full rate then, if known.
        mutating func hold(fullRate: Double?, reason: Reason? = nil) {
            held = true
            self.fullRate = fullRate
            self.reason = reason
            pending = []
        }

        /// Held for late answers: judged held by its answers, not its frames.
        var answersDecide: Bool { held && reason == .answers }

        /// Let go for good on this site: held, it scrolled slower than at the full rate.
        mutating func release() {
            self = Judge(site: site)
            released = true
        }

        /// Whether a held page is still measured, to tell whether holding helps.
        var measuresHeld: Bool { held && verdict == nil }

        /// Adds the gaps between a held page's frames, in ms. The verdict once two of the last three windows agree:
        /// slower when it draws under `slowerShare` of what it drew at the full rate or of 60, whichever is fewer.
        /// Slower with nothing to compare, it's let go to be measured at the full rate again; slower against what it
        /// drew there, it's let go for good.
        mutating func addHeld(_ gaps: [Double]) -> Verdict? {
            guard measuresHeld, !answersDecide else { return nil }
            pending += gaps.filter { $0 > 0 && $0 < Self.pause }
            let spent = pending.reduce(0, +)
            guard spent >= Self.window else { return nil }
            heldRates = Array((heldRates + [Double(pending.count) * 1000 / spent]).suffix(Self.recent))
            pending = []
            let floor = Self.slowerShare * min(fullRate ?? 60, 60)
            let slower = heldRates.filter { $0 < floor }.count
            if slower >= Self.slowNeeded {
                if fullRate == nil { self = Judge(site: site) } else { release() }
                return .slower
            }
            if heldRates.count - slower >= Self.slowNeeded { verdict = .helps }
            return verdict
        }

        /// Adds the gaps between a page's frames, in ms, on a display drawing every `interval` ms, measured while
        /// `reason`. True when this holds the page.
        mutating func add(_ gaps: [Double], interval: Double, reason: Reason = .scrolling) -> Bool {
            guard !held, !released, interval > 0 else { return false }
            if interval != pendingInterval { pending = []; pendingInterval = interval }
            pending += gaps.filter { $0 > 0 && $0 < Self.pause }
            let spent = pending.reduce(0, +)
            guard spent >= Self.window else { return false }
            windows = Array((windows + [Self.missed(pending, interval: interval)]).suffix(Self.recent))
            fullRates = Array((fullRates + [Double(pending.count) * 1000 / spent]).suffix(Self.recent))
            judged += 1
            pending = []
            if windows.filter({ $0 > Self.slowShare }).count >= Self.slowNeeded {
                held = true
                self.reason = reason
                fullRate = fullRates.reduce(0, +) / Double(fullRates.count)
            }
            return held
        }

        /// Adds how late clicks and keys were answered at the full rate, in ms. True when two of the last three were
        /// late, which holds the page: one drawing at a fast display's rate can leave its own tasks waiting (#687).
        /// A site let go for scrolling slower held still is: late answers are another sign, with their own let-go.
        mutating func addAnswers(_ late: [Double]) -> Bool {
            guard !held, !answersOff, !late.isEmpty else { return false }
            answers = Array((answers + late).suffix(Self.recent))
            guard answers.filter({ $0 >= Self.lateAnswer }).count >= Self.slowNeeded else { return false }
            held = true
            reason = .answers
            fullAnswer = answers.reduce(0, +) / Double(answers.count)
            pending = []
            return true
        }

        /// Adds how late a page held for late answers answers now. The verdict once two of the last three agree:
        /// still late, and no quicker than `stillLateShare` of before, is `slower`. Let go with nothing to compare,
        /// it's measured at the full rate again; against what it answered there, answers hold it no more.
        mutating func addHeldAnswers(_ late: [Double]) -> Verdict? {
            guard measuresHeld, answersDecide, !late.isEmpty else { return nil }
            heldAnswers = Array((heldAnswers + late).suffix(Self.recent))
            let floor = max(Self.lateAnswer, Self.stillLateShare * (fullAnswer ?? 0))
            let still = heldAnswers.filter { $0 >= floor }.count
            if still >= Self.slowNeeded {
                let compared = fullAnswer != nil
                self = Judge(site: site)
                answersOff = compared
                return .slower
            }
            if heldAnswers.count - still >= Self.slowNeeded { verdict = .helps }
            return verdict
        }

        /// The share of the display's frames that brought nothing new of the page.
        static func missed(_ gaps: [Double], interval: Double) -> Double {
            let spent = gaps.reduce(0, +)
            guard spent > 0, interval > 0 else { return 0 }
            return max(0, 1 - Double(gaps.count) * interval / spent)
        }
    }

    /// Sites held near 60, so their pages start held after a relaunch too: the latest `maxSites`, each for `keptFor`
    /// after it was last held. Never from a private window; cleared with History or the site's data. The sites let go
    /// because holding made them slower are kept the same way, so they aren't held again.
    struct HeldSites: Equatable, Codable {
        static let maxSites = 200
        static let keptFor: TimeInterval = 30 * 24 * 60 * 60

        /// When each was last held.
        private(set) var sites: [String: Date] = [:]
        /// What each drew at the full rate, in frames per second, when it was held.
        private(set) var fullRates: [String: Double] = [:]
        /// When each was let go, as it scrolled slower held.
        private(set) var released: [String: Date] = [:]
        /// Why each was held, when known.
        private(set) var reasons: [String: Judge.Reason] = [:]

        private enum CodingKeys: String, CodingKey { case sites, fullRates, released, reasons }

        init() {}

        /// A list from before #602 has only its sites.
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            sites = try values.decode([String: Date].self, forKey: .sites)
            fullRates = try values.decodeIfPresent([String: Double].self, forKey: .fullRates) ?? [:]
            released = try values.decodeIfPresent([String: Date].self, forKey: .released) ?? [:]
            reasons = (try? values.decodeIfPresent([String: Judge.Reason].self, forKey: .reasons)) ?? [:]
        }

        var isEmpty: Bool { sites.isEmpty && released.isEmpty }

        func contains(_ site: String, now: Date = Date()) -> Bool {
            guard let date = sites[site] else { return false }
            return now.timeIntervalSince(date) < Self.keptFor
        }

        func isReleased(_ site: String, now: Date = Date()) -> Bool {
            guard let date = released[site] else { return false }
            return now.timeIntervalSince(date) < Self.keptFor
        }

        func fullRate(_ site: String) -> Double? { fullRates[site] }

        func reason(_ site: String) -> Judge.Reason? { reasons[site] }

        mutating func insert(_ site: String, fullRate: Double? = nil, reason: Judge.Reason? = nil, now: Date = Date()) {
            sites[site] = now
            fullRates[site] = fullRate
            reasons[site] = reason
            // Held for late answers, it's held again at its next page, whatever its scrolling once showed.
            if reason == .answers { released[site] = nil }
            prune(now: now)
        }

        /// Holding made it slower: not held, and not held again.
        mutating func release(_ site: String, now: Date = Date()) {
            sites[site] = nil
            fullRates[site] = nil
            reasons[site] = nil
            released[site] = now
            prune(now: now)
        }

        /// Not held, to be measured at the full rate again.
        mutating func remove(_ site: String) {
            sites[site] = nil
            fullRates[site] = nil
            reasons[site] = nil
        }

        private mutating func prune(now: Date) {
            for list: WritableKeyPath<HeldSites, [String: Date]> in [\.sites, \.released] {
                self[keyPath: list] = self[keyPath: list].filter { now.timeIntervalSince($0.value) < Self.keptFor }
                if self[keyPath: list].count > Self.maxSites {
                    for old in self[keyPath: list].sorted(by: { $0.value < $1.value }).prefix(self[keyPath: list].count - Self.maxSites) {
                        self[keyPath: list][old.key] = nil
                    }
                }
            }
            fullRates = fullRates.filter { sites[$0.key] != nil }
            reasons = reasons.filter { sites[$0.key] != nil }
        }

        /// Lets go of one site (covering its subdomains, and the site it's under), the ones held since a time, or all.
        mutating func forget(site: String? = nil, since: Date? = nil) {
            for list: WritableKeyPath<HeldSites, [String: Date]> in [\.sites, \.released] {
                if let site {
                    self[keyPath: list] = self[keyPath: list].filter { key, _ in !(key == site || key.hasSuffix("." + site) || site.hasSuffix("." + key)) }
                } else if let since {
                    self[keyPath: list] = self[keyPath: list].filter { $0.value < since }
                } else {
                    self[keyPath: list] = [:]
                }
            }
            fullRates = fullRates.filter { sites[$0.key] != nil }
            reasons = reasons.filter { sites[$0.key] != nil }
        }
    }

    static let heldFileName = "Held Near 60.plist"
    private static var file: URL { Paths.file(heldFileName) }
    private static var loadedHeld: HeldSites?
    private static let disk = DispatchQueue(label: "app.zigzag.frame-pacing", qos: .utility)

    /// The sites held, read from the data folder once.
    static var held: HeldSites {
        get {
            if let loadedHeld { return loadedHeld }
            let read = (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(HeldSites.self, from: $0) } ?? HeldSites()
            loadedHeld = read
            return read
        }
        set {
            guard newValue != held else { return }
            loadedHeld = newValue
            let url = file
            let data = newValue.isEmpty ? nil : try? PropertyListEncoder().encode(newValue)
            disk.async {
                guard let data else { try? FileManager.default.removeItem(at: url); return }
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    /// History or a site's data cleared: the sites held go with it.
    static func forget(site: String? = nil, since: Date? = nil) { held.forget(site: site, since: since) }

    /// Waits for the list to be written, and forgets what was read (tests).
    static func reloadHeld() {
        disk.sync {}
        loadedHeld = nil
    }

    /// Main frame only. Asks once whether to measure; then, from a scroll until 200 ms after the last one, and for a
    /// second after a click or key, sends the gaps between animation frames about once a second. Nothing runs between
    /// them. Told to settle, it says when scrolling, clicks and keys have been still for `stillFor` ms with no button
    /// held and no field in the page focused, and stops, or measures again if told to; told to stop, it stops. Keys
    /// typed in a field don't measure: the hide and show that changes the rate would take the field's focus. Told to
    /// wait, as media has played in it in sight, it says so again once it's hidden or after more input. A press before
    /// any media is known to have played asks Zigzag to look, as the press may pause it.
    static let stillFor = 300
    /// How long frames are measured after a click or key, in ms.
    static let afterInput = 1000

    static let script = WKUserScript(source: """
    (() => {
      if (window !== window.top || window.__zigzagPacing) return;
      window.__zigzagPacing = true;
      const post = (body) => window.webkit.messageHandlers.\(messageName).postMessage(body);
      post({}).then((measures) => {
        if (!measures) return;
        let gaps = [], spent = 0, last = 0, until = 0, running = false, done = false, settling = false, still = 0;
        let why = 'scrolling', down = false, answers = [];
        const send = () => {
          if ((!gaps.length && !answers.length) || settling) return;
          const sent = gaps, said = answers;
          gaps = []; answers = []; spent = 0;
          post({ gaps: sent, answers: said, why }).then((more) => { if (more === 'settle') settle(); else if (!more) stop(); }, () => {});
        };
        const frame = (t) => {
          if (settling) { running = false; last = 0; return; }
          if (last) { const gap = Math.round((t - last) * 10) / 10; gaps.push(gap); spent += gap; }
          last = t;
          if (spent >= 1000) send();
          if (done || document.hidden || performance.now() > until) { running = false; last = 0; send(); return; }
          requestAnimationFrame(frame);
        };
        const options = { capture: true, passive: true };
        const listen = (on) => {
          const change = on ? addEventListener : removeEventListener;
          change('scroll', scrolled, options);
          for (const type of ['pointerdown', 'keydown']) change(type, pressed, options);
          for (const type of ['pointerup', 'pointercancel']) change(type, lifted, options);
          for (const type of ['blur', 'visibilitychange']) change(type, left, options);
        };
        const editable = (el) => {
          while (el && el.shadowRoot && el.shadowRoot.activeElement) el = el.shadowRoot.activeElement;
          if (!el) return false;
          if (el.isContentEditable || ['TEXTAREA', 'SELECT', 'IFRAME'].includes(el.tagName)) return true;
          return el.tagName === 'INPUT' && !/^(button|checkbox|radio|range|color|file|submit|reset|image|hidden)$/i.test(el.type);
        };
        const typing = () => !document.hidden && editable(document.activeElement);
        const stop = () => { done = true; clearTimeout(still); listen(false); };
        // Media playing or played, in shadow roots too.
        const media = (root) => Array.from(root.querySelectorAll('*')).some((el) =>
          ((el.tagName === 'VIDEO' || el.tagName === 'AUDIO') && (!el.paused || el.played.length > 0)) || (el.shadowRoot && media(el.shadowRoot)));
        let played = false;
        // Remember playback even after a feed removes the video. No need to search the page again (#1019).
        const hasPlayed = () => played || window.__zigzagMedia?.played;
        const playing = () => hasPlayed() || (played = media(document));
        const stilled = () => {
          if (down) { still = setTimeout(stilled, \(stillFor)); return; }
          // Waits for the field to lose focus, the page to be hidden, or the next scroll or click.
          if (typing()) return;
          const wasHidden = document.hidden;
          stop();
          post({ still: true, playing: playing() }).then((more) => {
            if (more !== true && more !== 'wait') return;
            done = false; settling = more === 'wait';
            // Waiting confirms playback even in a closed shadow root or another frame.
            if (settling) played = true;
            listen(true);
            // A hide during the round trip had no listener. Retry once for that transition.
            if (settling && !wasHidden && document.hidden) left();
          }, () => {});
        };
        const settle = () => { settling = true; gaps = []; answers = []; clearTimeout(still); still = setTimeout(stilled, \(stillFor)); };
        const start = (ms, reason) => {
          if (done || document.readyState !== 'complete') return;
          if (settling) { clearTimeout(still); still = setTimeout(stilled, \(stillFor)); return; }
          why = reason;
          until = Math.max(until, performance.now() + ms);
          if (!running) { running = true; requestAnimationFrame(frame); }
        };
        const scrolled = () => start(200, 'scrolling');
        const pressed = (event) => {
          if (event.type === 'pointerdown') down = true;
          else if (typing()) return;
          if (!event.isTrusted) return;
          if (!hasPlayed()) post({ pressed: true }).then((known) => { if (known === true) played = true; }, () => {});
          start(\(afterInput), 'input');
          if (!done && !settling && document.readyState === 'complete') answer(event);
        };
        // How late a task queued now runs, from the press: the page's own click handlers wait as long.
        const answer = (event) => {
          const now = performance.now(), at = event.timeStamp > 0 && event.timeStamp <= now ? event.timeStamp : now;
          setTimeout(() => {
            if (done || settling) return;
            answers.push(Math.round(performance.now() - at));
            if (!running) send();
          }, 0);
        };
        const lifted = () => { down = false; };
        const left = () => { if (settling) { clearTimeout(still); still = setTimeout(stilled, \(stillFor)); } };
        listen(true);
      }, () => {});
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)

    /// Every frame, embeds included whatever their site: says once when media first plays in it.
    static let frameScript = WKUserScript(source: """
    (() => {
      if (window.__zigzagMedia) return;
      const media = window.__zigzagMedia = { played: false };
      addEventListener('playing', () => {
        media.played = true;
        window.webkit.messageHandlers.\(messageName).postMessage({ media: true }).catch(() => {});
      }, { capture: true, once: true });
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient)

    static func attach(to controller: WKUserContentController) {
        controller.addUserScript(script)
        controller.addUserScript(frameScript)
        controller.addScriptMessageHandler(Messages.shared, contentWorld: .defaultClient, name: messageName)
        watchPower()
    }

    private final class Page {
        var judge = Judge()
        /// Whether the page's setting holds it near 60 now.
        var near60: Bool
        /// Media has played in the page, in any frame, since it started: in sight, its rate waits (#1019).
        var played = false
        init(near60: Bool) { self.near60 = near60 }
    }

    private static let pages = NSMapTable<WKWebView, Page>.weakToStrongObjects()
    /// Pages made near 60 because WebKit was slowing them (`throttled`).
    private static let madeNear60 = NSHashTable<WKPreferences>.weakObjects()

    #if DEBUG
    /// perfsuite: pages are judged but never held, so every run scrolls at the same rate.
    static var keepsRate = false
    #endif

    /// Whether this web view is held near 60 fps, for its site or while WebKit slows pages.
    static func holds(_ webView: WKWebView) -> Bool { pages.object(forKey: webView)?.near60 == true }

    /// How this web view's page is judged (tests).
    static func judge(of webView: WKWebView) -> Judge? { pages.object(forKey: webView)?.judge }

    /// Low Power Mode or a hot Mac: WebKit slows pages itself, so they start near 60 and aren't lifted above it.
    static var throttled: () -> Bool = {
        PowerSaving.lowPowerMode || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    }

    /// A page being made (`FeatureFlags.apply`): near 60 while WebKit slows pages, unless every page already is.
    static func starting(_ preferences: WKPreferences) {
        guard !FeatureFlags.pagesStartNear60FPS, throttled() else { return }
        FeatureFlags.engine.set(true, key: FeatureFlags.sixtyFPSKey, in: preferences)
        madeNear60.add(preferences)
    }

    /// What the page script hears back.
    enum Reply: Equatable {
        case measure, stop
        /// Held: say when scrolling has stopped, so the page's rate changes then.
        case settle
        /// Still, but media has played in it in sight: say again once it's hidden, or after the next input.
        case wait

        var body: Any {
            switch self {
            case .measure: true
            case .stop: false
            case .settle: "settle"
            case .wait: "wait"
            }
        }
    }

    private static func page(for webView: WKWebView) -> Page {
        if let page = pages.object(forKey: webView) { return page }
        let page = Page(near60: madeNear60.contains(webView.configuration.preferences))
        pages.setObject(page, forKey: webView)
        return page
    }

    /// What a page sent: nothing as it starts, `gaps`, or `still` once scrolling stopped after it was held.
    /// `rate` stands in for the display's (tests).
    static func received(_ body: [String: Any], site: String, from webView: WKWebView, rate: Int? = nil) -> Reply {
        // Held near 60 by choice (Settings › Developer › Feature Flags): nothing to measure, nothing to change.
        guard !site.isEmpty, !FeatureFlags.pagesStartNear60FPS else { return .stop }
        let page = page(for: webView)
        if body["still"] != nil {
            // Hiding a page in sight pauses its video and drops a click that lands meanwhile, and one paused by a
            // click is resumed by the next: a page that played media waits until it's out of sight (#1019).
            if body["playing"] as? Bool == true { page.played = true }
            if page.played, inSight(webView), (page.judge.held || throttled()) != page.near60 { return .wait }
            apply(webView, page)
            return measures(page) ? .measure : .stop
        }
        guard let raw = body["gaps"] as? [Any] else {
            page.played = false
            // A page starting: another site starts over, and one held before starts held, before any scroll; one let
            // go before isn't held again.
            if page.judge.visit(site) {
                if held.isReleased(site) {
                    page.judge.release()
                } else if held.contains(site) {
                    page.judge.hold(fullRate: held.fullRate(site), reason: held.reason(site))
                    let isPrivate = !webView.configuration.websiteDataStore.isPersistent
                    DebugRecording.record(.framePacing,
                                         "held before: reason=\(held.reason(site)?.rawValue ?? "unknown")",
                                         site: site, isPrivate: isPrivate)
                    debugLog("framepacing \(site) held near 60 fps: held before")
                }
            }
            apply(webView, page)
            return measures(page) ? .measure : .stop
        }
        guard measures(page) else { return .stop }
        let gaps = raw.compactMap { ($0 as? NSNumber)?.doubleValue }
        let answers = (body["answers"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        // Read each time, so a window moved to another display is judged at that display's rate.
        guard let fps = rate ?? webView.window?.screen?.maximumFramesPerSecond, fps > 60 else { return .measure }
        if page.judge.held { return judgeHeld(gaps, answers: answers, site: site, webView: webView, page: page) }
        // Slowed by WebKit, the page is judged at the 60 it's held to.
        let interval = 1000 / Double(throttled() ? 60 : fps)
        var reason = Judge.Reason(rawValue: body["why"] as? String ?? "") ?? .scrolling
        // Already near 60 while WebKit slows pages: late answers there aren't the display's doing.
        var holds = !throttled() && page.judge.addAnswers(answers)
        if holds {
            reason = .answers
        } else {
            let before = page.judge.judged
            holds = page.judge.add(gaps, interval: interval, reason: reason)
            if page.judge.judged != before, let last = page.judge.windows.last {
                debugLog("framepacing \(site) missed \(Int((last * 100).rounded()))% of \(Int(1000 / interval)) Hz frames \(reason == .input ? "after a click or key" : "while scrolling")")
            }
        }
        guard holds else { return .measure }
        #if DEBUG
        if keepsRate { page.judge = Judge(site: site); return .measure }
        #endif
        if webView.configuration.websiteDataStore.isPersistent { held.insert(site, fullRate: page.judge.fullRate, reason: reason) }
        let isPrivate = !webView.configuration.websiteDataStore.isPersistent
        if reason == .answers {
            let answers = page.judge.answers.map { "\(Int($0))" }.joined(separator: " ")
            let summary = "held near 60 fps for late answers: \(answers) ms at \(fps) Hz"
            DebugRecording.record(.framePacing, summary, site: site, isPrivate: isPrivate)
            debugLog("framepacing \(site) held near 60 fps once it's still: clicks answered \(page.judge.answers.map { "\(Int($0)) ms" }.joined(separator: " ")) late at \(fps) Hz")
        } else {
            let missed = page.judge.windows.map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " ")
            let summary = "held near 60 fps while \(reason.rawValue): missed \(missed) at \(fps) Hz"
            DebugRecording.record(.framePacing, summary, site: site, isPrivate: isPrivate)
            debugLog("framepacing \(site) held near 60 fps once it's still: missed \(page.judge.windows.map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " "))")
        }
        return .settle
    }

    /// Whether media has played in this web view's page since it started.
    static func played(_ webView: WKWebView) -> Bool { pages.object(forKey: webView)?.played == true }

    /// Media played in a frame of the page.
    static func mediaPlayed(in webView: WKWebView) { page(for: webView).played = true }

    /// Shown in a window that's on screen: changing its rate hides it for a moment.
    private static func inSight(_ webView: WKWebView) -> Bool {
        guard let window = webView.window, !webView.isHiddenOrHasHiddenAncestor else { return false }
        return window.occlusionState.contains(.visible)
    }

    /// Whether the page script goes on measuring: at the full rate until a page is held, and held until it's known
    /// whether that helps. Not while WebKit slows pages, which holds them near 60 itself.
    private static func measures(_ page: Page) -> Bool {
        if page.judge.released { return false }
        return page.judge.held ? page.judge.measuresHeld && !throttled() : true
    }

    /// A held page's frames, or its answers when held for late ones: slower than at the full rate, or no quicker,
    /// it goes back there once scrolling stops.
    private static func judgeHeld(_ gaps: [Double], answers: [Double], site: String, webView: WKWebView, page: Page) -> Reply {
        let byAnswers = page.judge.answersDecide
        let isPrivate = !webView.configuration.websiteDataStore.isPersistent
        switch byAnswers ? page.judge.addHeldAnswers(answers) : page.judge.addHeld(gaps) {
        case nil: return .measure
        case .helps:
            if byAnswers {
                let measured = page.judge.heldAnswers.map { "\(Int($0)) ms" }.joined(separator: " ")
                DebugRecording.record(.framePacing, "near 60 fps answers sooner: \(measured)", site: site, isPrivate: isPrivate)
                debugLog("framepacing \(site) near 60 fps answers sooner: \(page.judge.heldAnswers.map { "\(Int($0)) ms" }.joined(separator: " "))")
            } else {
                let rates = page.judge.heldRates.map { "\(Int($0.rounded())) fps" }.joined(separator: " ")
                DebugRecording.record(.framePacing, "near 60 fps keeps up: \(rates)", site: site, isPrivate: isPrivate)
                debugLog("framepacing \(site) near 60 fps keeps up: \(page.judge.heldRates.map { "\(Int($0.rounded())) fps" }.joined(separator: " "))")
            }
            return .stop
        case .slower:
            if webView.configuration.websiteDataStore.isPersistent {
                if page.judge.released { held.release(site) } else { held.remove(site) }
            }
            DebugRecording.record(.framePacing, "\(byAnswers ? "no quicker" : "slower") near 60 fps, back to the full rate once it's still",
                                 site: site, isPrivate: isPrivate)
            debugLog("framepacing \(site) \(byAnswers ? "no quicker" : "slower") near 60 fps, back to the full rate once it's still")
            return .settle
        }
    }

    /// The page's setting brought in line: near 60 when held or while WebKit slows pages, the full rate otherwise.
    private static func apply(_ webView: WKWebView, _ page: Page) {
        let wanted = page.judge.held || throttled()
        guard wanted != page.near60 else { return }
        page.near60 = wanted
        setNear60(wanted, webView)
    }

    private static var watching = false

    /// Low Power Mode or the Mac's heat changed: pages out of sight take the new rate when next shown; pages in
    /// sight at their next page, never mid-scroll.
    private static func watchPower() {
        guard !watching else { return }
        watching = true
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { powerChanged() }
            }
        }
    }

    static func powerChanged() {
        guard !FeatureFlags.pagesStartNear60FPS else { return }
        for webView in pages.keyEnumerator().allObjects.compactMap({ $0 as? WKWebView }) {
            guard webView.window == nil || webView.isHidden, let page = pages.object(forKey: webView) else { continue }
            apply(webView, page)
        }
    }

    private static func setNear60(_ on: Bool, _ webView: WKWebView) {
        FeatureFlags.engine.set(on, key: FeatureFlags.sixtyFPSKey, in: webView.configuration.preferences)
        refresh(webView)
    }

    /// WebKit takes a page's new frame rate when it's next shown: hidden and shown again before the screen updates.
    /// A page out of sight takes it when it's shown.
    private static func refresh(_ webView: WKWebView) {
        let after = NSSelectorFromString("_doAfterActivityStateUpdate:")
        guard webView.window != nil, !webView.isHidden, webView.responds(to: after) else { return }
        typealias After = @convention(c) (AnyObject, Selector, @escaping @convention(block) () -> Void) -> Void
        let hidden = Hidden(webView, focus: webView.window?.firstResponder)
        webView.isHidden = true
        // Its last frame stays on screen: a commit before it's shown again would otherwise draw it blank.
        webView.layer?.isHidden = false
        unsafeBitCast(webView.method(for: after), to: After.self)(webView, after, { hidden.show() })
        // Should WebKit not answer, shown after a moment: the next turn came before WebKit saw it hidden (#687).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { hidden.show() }
    }

    /// A web view hidden for a moment, shown again once.
    private final class Hidden: @unchecked Sendable {
        private weak var webView: WKWebView?
        /// What had the keyboard: hiding the page takes it away, so it gets it back.
        private weak var focus: NSResponder?
        private var shown = false

        init(_ webView: WKWebView, focus: NSResponder?) {
            self.webView = webView
            self.focus = focus
        }

        func show() {
            MainActor.assumeIsolated {
                guard !shown else { return }
                shown = true
                webView?.isHidden = false
                // Only if nothing took the keyboard meanwhile (#739).
                if let focus, let window = webView?.window, window.firstResponder == nil || window.firstResponder === window {
                    window.makeFirstResponder(focus)
                }
            }
        }
    }

    private final class Messages: NSObject, WKScriptMessageHandlerWithReply {
        static let shared = Messages()

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard let webView = message.webView else { return replyHandler(false, nil) }
            let body = message.body as? [String: Any] ?? [:]
            if body["media"] as? Bool == true {
                FramePacing.mediaPlayed(in: webView)
                return replyHandler(nil, nil)
            }
            guard message.frameInfo.isMainFrame else { return replyHandler(false, nil) }
            let host = message.frameInfo.securityOrigin.host
            let site = host.isEmpty ? "" : PublicSuffix.registrableDomain(host) ?? host
            guard body["still"] != nil || body["pressed"] != nil else {
                return replyHandler(FramePacing.received(body, site: site, from: webView).body, nil)
            }
            let pressed = body["pressed"] != nil, playing = body["playing"] as? Bool == true
            if playing || FramePacing.played(webView) {
                if pressed { return replyHandler(true, nil) }
                return replyHandler(FramePacing.received(body, site: site, from: webView).body, nil)
            }
            // WebKit sees media the page's script can't: in closed shadow roots and frames of any site.
            webView.requestMediaPlaybackState { state in
                if state == .playing { FramePacing.mediaPlayed(in: webView) }
                if pressed { return replyHandler(FramePacing.played(webView), nil) }
                replyHandler(FramePacing.received(["still": true, "playing": playing], site: site, from: webView).body, nil)
            }
        }
    }
}
