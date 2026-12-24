import CoreLocation
import WebKit

/// Where a page's `navigator.geolocation` gets its position. WebKit on macOS has no location source of its own (only
/// iOS falls back to Core Location, in WebGeolocationManagerProxy), so without one a site you allow never gets an
/// answer, and macOS never asks you or lists Zigzag under Location Services. Zigzag gives WebKit one through its C API,
/// as Safari does, backed by Core Location. Core Location is only started once a page you allowed asks (`SitePermissions`).
@MainActor
final class PageLocation: NSObject, CLLocationManagerDelegate {
    static let shared = PageLocation()

    /// Puts the location scripts into this configuration; the pool gets its source from `attach(toPoolOf:)`.
    static func attach(to configuration: WKWebViewConfiguration) {
        let controller = configuration.userContentController
        if !controller.userScripts.contains(where: { $0.source.hasPrefix(watchMarker) }) {
            controller.addUserScript(WKUserScript(source: watchMarker + "\n" + watchTracker, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: false, in: .page))
        }
        PageGuard.attach(to: configuration)
    }

    /// Gives the process pool this web view uses the location source; once per pool. Read from the made web view,
    /// since reading a fresh configuration's pool makes WebKit create a new one (#653). Where WebKit no longer answers
    /// the pool, the page gets no source and location asks fail as unsupported.
    static func attach(toPoolOf webView: WKWebView) {
        guard let pool = WebKitPrivateAPI.processPool(of: webView.configuration) else { return }
        shared.attach(to: pool)
    }

    private static let watchMarker = "/* location watches */"
    /// Guards `navigator.geolocation` from document start, on its prototype, so a Block can refuse the page and end
    /// the watches running (#545); WebKit's watch ids are random, so they can't be cleared without knowing them. The
    /// methods keep their names and lengths and read as native. A refusal comes later, as the platform's does. Its
    /// channel is `PageGuard`'s.
    static let watchTracker = """
    (() => {
      const G = window.Geolocation && Geolocation.prototype;
      if (!G || ![G.getCurrentPosition, G.watchPosition, G.clearWatch].every((f) => typeof f === 'function')) return;
      \(PageGuard.nativeLook)
      const native = { getCurrentPosition: G.getCurrentPosition, watchPosition: G.watchPosition, clearWatch: G.clearWatch };
      const watches = new Map();
      let blocked = false, asked = false;
      const fail = (failure) => {
        if (typeof failure !== 'function') return;
        const error = { code: 1, message: 'User denied Geolocation', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 };
        try { if (typeof saved.PositionError === 'function') apply(saved.setPrototypeOf, Object, [error, saved.PositionError.prototype]); } catch (e) {}
        apply(saved.setTimeout, window, [() => { try { failure(error); } catch (e) {} }, 0]);
      };
      const wrapped = {
        getCurrentPosition(successCallback) {
          if (blocked) { fail(arguments[1]); return; }
          asked = true;
          return apply(native.getCurrentPosition, this, arguments);
        },
        watchPosition(successCallback) {
          if (blocked) { fail(arguments[1]); return Math.floor(Math.random() * 2147483646) + 1; }
          asked = true;
          const id = apply(native.watchPosition, this, arguments);
          try { apply(saved.mapSet, watches, [id, [this, arguments[1]]]); } catch (e) {}
          return id;
        },
        clearWatch(watchId) {
          try { apply(saved.mapDelete, watches, [watchId]); } catch (e) {}
          return apply(native.clearWatch, this, arguments);
        }
      };
      for (const name of Object.keys(wrapped)) {
        looksNative(wrapped[name], native[name]);
        G[name] = wrapped[name];
      }
      const clear = native.clearWatch;
      \(PageGuard.listen(to: [.blockLocation, .allowLocation, .askLocation], body: watchCommand))
    })();
    """

    private static let watchCommand = """
    (command) => {
      if (command === 'allowLocation') { blocked = false; return; }
      // A document that asked before may still have WebKit's earlier Allow, so it stays refused until the next load.
      if (command === 'askLocation') { if (!asked) blocked = false; return; }
      if (command !== 'blockLocation') return;
      blocked = true;
      apply(saved.mapForEach, watches, [(watch, id) => {
        try { apply(clear, watch[0], [id]); } catch (e) {}
        fail(watch[1]);
      }]);
      apply(saved.mapClear, watches, []);
    }
    """

    /// Whether this WebKit has the C API the source goes through.
    static var isAvailable: Bool { API.shared != nil }
    /// How many process pools have the source.
    static var attachedPools: Int { shared.pools.count }
    /// Whether this process pool has the source.
    static func hasSource(_ pool: AnyObject) -> Bool { shared.pools[ObjectIdentifier(pool)] != nil }

    private typealias Ref = UnsafeRawPointer
    /// A WebKit geolocation manager (one per process pool), by address, so it can cross to the main actor.
    private typealias Manager = UInt
    private typealias GetManager = @convention(c) (Ref) -> Ref?
    private typealias SetProvider = @convention(c) (Ref, Ref) -> Void
    private typealias DidChange = @convention(c) (Ref, Ref) -> Void
    private typealias DidFail = @convention(c) (Ref) -> Void
    private typealias Release = @convention(c) (Ref) -> Void
    private typealias MakePosition = @convention(c) (Double, Double, Double, Double, Bool, Double, Bool, Double, Bool, Double,
                                                     Bool, Double, Bool, Double) -> Ref?

    /// WebKit's C API (WKContext.h, WKGeolocationManager.h, WKGeolocationPosition.h), exported but not in the SDK.
    private struct API {
        let getManager: GetManager, setProvider: SetProvider, didChange: DidChange, didFail: DidFail
        let release: Release, makePosition: MakePosition

        static let shared: API? = {
            guard let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW) else { return nil }
            func load<T>(_ name: String, as type: T.Type) -> T? { dlsym(webKit, name).map { unsafeBitCast($0, to: type) } }
            guard let getManager = load("WKContextGetGeolocationManager", as: GetManager.self),
                  let setProvider = load("WKGeolocationManagerSetProvider", as: SetProvider.self),
                  let didChange = load("WKGeolocationManagerProviderDidChangePosition", as: DidChange.self),
                  let didFail = load("WKGeolocationManagerProviderDidFailToDeterminePosition", as: DidFail.self),
                  let release = load("WKRelease", as: Release.self),
                  let makePosition = load("WKGeolocationPositionCreate_c", as: MakePosition.self) else { return nil }
            return API(getManager: getManager, setProvider: setProvider, didChange: didChange, didFail: didFail,
                       release: release, makePosition: makePosition)
        }()
    }

    /// WKGeolocationProviderV1: version, clientInfo, then startUpdating, stopUpdating and setEnableHighAccuracy.
    /// WebKit copies it; it's kept for the life of the app all the same.
    private static let provider: UnsafeMutableRawPointer = {
        typealias Update = @convention(c) (Ref?, Ref?) -> Void
        typealias Accuracy = @convention(c) (Ref?, Bool, Ref?) -> Void
        let start: Update = { manager, _ in
            guard let manager else { return }
            let key = Manager(bitPattern: manager)
            MainActor.assumeIsolated { PageLocation.shared.start(key) }
        }
        let stop: Update = { manager, _ in
            guard let manager else { return }
            let key = Manager(bitPattern: manager)
            MainActor.assumeIsolated { PageLocation.shared.stop(key) }
        }
        let accuracy: Accuracy = { manager, on, _ in
            guard let manager else { return }
            let key = Manager(bitPattern: manager)
            MainActor.assumeIsolated { PageLocation.shared.setHighAccuracy(on, for: key) }
        }
        let pointer = MemoryLayout<UnsafeRawPointer>.size
        let memory = UnsafeMutableRawPointer.allocate(byteCount: pointer * 5, alignment: MemoryLayout<UnsafeRawPointer>.alignment)
        memory.initializeMemory(as: UInt8.self, repeating: 0, count: pointer * 5)
        memory.storeBytes(of: Int32(1), as: Int32.self)
        memory.storeBytes(of: unsafeBitCast(start, to: UnsafeRawPointer.self), toByteOffset: pointer * 2, as: UnsafeRawPointer.self)
        memory.storeBytes(of: unsafeBitCast(stop, to: UnsafeRawPointer.self), toByteOffset: pointer * 3, as: UnsafeRawPointer.self)
        memory.storeBytes(of: unsafeBitCast(accuracy, to: UnsafeRawPointer.self), toByteOffset: pointer * 4, as: UnsafeRawPointer.self)
        return memory
    }()

    private lazy var locationManager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        return manager
    }()
    /// Pools given the source, kept so their geolocation managers stay valid.
    private var pools: [ObjectIdentifier: AnyObject] = [:]
    /// WebKit's geolocation managers with a page watching, and whether each wants high accuracy.
    private var watching: [Manager: Bool] = [:]

    private func attach(to pool: AnyObject) {
        let id = ObjectIdentifier(pool)
        guard pools[id] == nil, let api = API.shared else { return }
        // A WKContextRef is the WKProcessPool itself (API::Object::wrap).
        guard let manager = api.getManager(Unmanaged.passUnretained(pool).toOpaque()) else { return }
        pools[id] = pool
        api.setProvider(manager, Self.provider)
    }

    /// Lifts the refusal in a page of `site` open now, frame by frame, for a site just switched to Allow, or to Ask
    /// (`allowed` nil).
    func restore(in webView: WKWebView, allowed: Bool?, site: String, profile: UUID) {
        for frame in PageGuard.shared.frames(of: webView) {
            let origin: String? = if let frame { SiteOrigin.of(frame.securityOrigin) } else { site }
            guard let command = Self.restoring(allowed: allowed, frame: origin, site: site, profile: profile) else { continue }
            PageGuard.run(command, in: webView, frame: frame)
        }
    }

    /// What a frame's guard is told then. A frame from another site goes by its own kept answer, as its questions do;
    /// nil leaves it refused.
    static func restoring(allowed: Bool?, frame: String?, site: String, profile: UUID) -> PageGuard.Command? {
        var allowed = allowed
        if frame != site {
            allowed = SitePermissions.answerKey(frame: frame, page: site).flatMap { SitePermissions.location(origin: $0, profile: profile) }
        }
        return switch allowed {
        case true?: .allowLocation
        case false?: nil
        case nil: .askLocation
        }
    }

    /// Refuses a page open now its location, in every frame, and ends its watches; Core Location stops once no page
    /// watches. Best effort for a page set on getting around it: the kept Block holds from its next load.
    func block(in webView: WKWebView) {
        PageGuard.run(.blockLocation, in: webView)
    }

    /// What a page's ask gets, as Core Location stands: macOS asks you, the page gets an error, or it gets positions.
    enum Answer: Equatable { case ask, fail, update }

    /// Location Services off for the whole Mac (System Settings › Privacy & Security) → an error at once: macOS would
    /// never ask, and the page would otherwise wait forever. Not asked yet → macOS asks. Refused → an error.
    static func answer(servicesOn: Bool, status: CLAuthorizationStatus) -> Answer {
        guard servicesOn else { return .fail }
        switch status {
        case .notDetermined: return .ask
        case .denied, .restricted: return .fail
        default: return .update
        }
    }

    private var answer: Answer {
        Self.answer(servicesOn: CLLocationManager.locationServicesEnabled(), status: locationManager.authorizationStatus)
    }

    private func start(_ manager: Manager) {
        watching[manager] = watching[manager] ?? false
        switch answer {
        case .ask:
            // macOS asks you now; the answer comes back in locationManagerDidChangeAuthorization.
            locationManager.requestWhenInUseAuthorization()
        case .fail:
            fail(manager)
        case .update:
            if let last = locationManager.location, -last.timestamp.timeIntervalSinceNow < 60 { send(last, to: [manager]) }
            updateAccuracy()
            locationManager.startUpdatingLocation()
        }
    }

    private func stop(_ manager: Manager) {
        watching[manager] = nil
        if watching.isEmpty { locationManager.stopUpdatingLocation() } else { updateAccuracy() }
    }

    private func setHighAccuracy(_ on: Bool, for manager: Manager) {
        guard watching[manager] != nil else { return }
        watching[manager] = on
        updateAccuracy()
    }

    private func updateAccuracy() {
        locationManager.desiredAccuracy = watching.values.contains(true) ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
    }

    private func send(_ location: CLLocation, to managers: [Manager]) {
        guard let api = API.shared else { return }
        let altitude = location.verticalAccuracy >= 0, heading = location.course >= 0, speed = location.speed >= 0
        let floor = location.floor.map { Double($0.level) }
        guard let position = api.makePosition(location.timestamp.timeIntervalSince1970,
                                              location.coordinate.latitude, location.coordinate.longitude, location.horizontalAccuracy,
                                              altitude, location.altitude, altitude, location.verticalAccuracy,
                                              heading, location.course, speed, location.speed,
                                              floor != nil, floor ?? 0) else { return }
        for manager in managers { if let manager = Ref(bitPattern: manager) { api.didChange(manager, position) } }
        api.release(position)
    }

    private func fail(_ manager: Manager) {
        guard let manager = Ref(bitPattern: manager) else { return }
        API.shared?.didFail(manager)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard !watching.isEmpty else { return }
            switch answer {
            case .ask:
                break
            case .fail:
                for page in watching.keys { fail(page) }
                locationManager.stopUpdatingLocation()
            case .update:
                updateAccuracy()
                locationManager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            guard let last = locations.last, last.horizontalAccuracy >= 0 else { return }
            send(last, to: Array(watching.keys))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated {
            // Not known yet: Core Location keeps trying.
            if (error as? CLError)?.code == .locationUnknown { return }
            for page in watching.keys { fail(page) }
        }
    }
}
