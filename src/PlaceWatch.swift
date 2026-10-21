import Cocoa
import CoreLocation

// ===========================================================================
// PlaceWatch
//
// Is she at the hospital? Then the doctor wears scrubs and the clinical tools
// come first. A Mac has no GPS: its fixes come from Wi-Fi, typically 50-150 m
// off, so each site is a 250 m circle, and leaving takes 100 m more than
// entering (one wobbly fix at the door must not flip her in and out).
//
// One-shot fixes only (requestLocation): at start, every 10 minutes while the
// Mac is awake, and on wake. Never continuous updates. The log gets place
// names, never coordinates.
//
// Authorization, for an LSUIElement agent like this one: macOS shows its own
// location prompt (a system alert, no app window needed) the first time the app
// asks, and remembers the answer per bundle id + code signature (stable since
// the signing commit, so it is asked once). macOS has no real "while in use"
// split: requestWhenInUseAuthorization is the call to make, and once she allows
// it the status reads authorizedAlways and one-shot fixes work whenever the app
// is running. Region monitoring (and requestAlwaysAuthorization) is not needed:
// a fix every 10 minutes is plenty to notice a hospital shift. While it is used,
// macOS shows the location arrow in the menu bar and lists LoulouBar under
// System Settings > Privacy & Security > Location Services.
// ===========================================================================

struct HospitalSite: Equatable {
    let name: String
    let lat: Double
    let lon: Double
    let radius: Double      // metres
}

enum HospitalSites {
    static let defaultRadius = 250.0

    /// Sources (checked 2026-10-21):
    ///  - Rizk: OpenStreetMap way 835249938 ("Rizk Hospital", Zahar St., Achrafieh), centre 33.88521, 35.51515;
    ///    Wikipedia "LAU Medical Center-Rizk Hospital" gives 33°53'08"N 35°30'54"E (33.88549, 35.51499), 30 m away.
    ///  - St. John's: OpenStreetMap way 1016333465 ("LAU Medical Centre - Saint John's Hospital"), centre
    ///    33.98228, 35.63117; LAU's own page (lau.edu.lb/about/locations/laumc/laumcsj.php) gives Seaside Road,
    ///    Jounieh, which is where that building is.
    static let builtIn = [
        HospitalSite(name: "LAU Rizk Hospital", lat: 33.8853, lon: 35.5151, radius: defaultRadius),
        HospitalSite(name: "LAU St. John's Hospital", lat: 33.9823, lon: 35.6312, radius: defaultRadius),
    ]

    /// ~/Documents/loulou/places.txt, optional. One site per line, tab-separated:
    ///     name<TAB>latitude<TAB>longitude[<TAB>radius in metres, default 250]
    /// A line with the same name as a built-in site replaces it (radius 0 switches it off); any other name is added.
    /// Blank lines and lines starting with # are ignored, and so is anything malformed.
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Documents/loulou/places.txt")

    static func parse(_ text: String) -> [HospitalSite] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 3, !f[0].isEmpty, let lat = Double(f[1]), let lon = Double(f[2]),
                  abs(lat) <= 90, abs(lon) <= 180 else { return nil }
            let r = f.count >= 4 && !f[3].isEmpty ? Double(f[3]) : defaultRadius
            guard let radius = r, radius >= 0 else { return nil }
            return HospitalSite(name: f[0], lat: lat, lon: lon, radius: radius)
        }
    }

    static func merge(_ base: [HospitalSite], _ extra: [HospitalSite]) -> [HospitalSite] {
        var out = base
        for s in extra {
            out.removeAll { $0.name.caseInsensitiveCompare(s.name) == .orderedSame }
            out.append(s)
        }
        return out.filter { $0.radius > 0 }
    }
}

/// The pure part: which site a fix puts her in, with hysteresis. The harness feeds it synthetic fixes.
struct Geofence {
    static let leaveMargin = 100.0
    /// A fix worse than this (an IP-based guess, kilometres wide) says nothing either way.
    static let worstAccuracy = 1000.0

    var sites: [HospitalSite]
    private(set) var inside: HospitalSite?

    init(sites: [HospitalSite]) { self.sites = sites }

    /// Returns true when the place changed.
    mutating func update(lat: Double, lon: Double, accuracy: Double) -> Bool {
        guard accuracy >= 0, accuracy <= Self.worstAccuracy else { return false }
        let before = inside?.name
        if let s = inside, let still = sites.first(where: { $0.name == s.name }),
           Self.distance(lat, lon, still.lat, still.lon) <= still.radius + Self.leaveMargin {
            inside = still
        } else {
            inside = sites.map { ($0, Self.distance(lat, lon, $0.lat, $0.lon)) }
                .filter { $0.1 <= $0.0.radius }
                .min { $0.1 < $1.1 }?.0
        }
        return inside?.name != before
    }

    /// Great-circle distance in metres (haversine).
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_000.0, rad = Double.pi / 180
        let dLat = (lat2 - lat1) * rad, dLon = (lon2 - lon1) * rad
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

final class PlaceWatch: NSObject, CLLocationManagerDelegate {

    /// The hospital she is at, or nil.
    private(set) var current: String?
    var atHospital: Bool { current != nil }
    /// Called on the main thread when she arrives at or leaves a site.
    var onPlace: ((String?) -> Void)?

    static let fixEvery: TimeInterval = 600

    /// --fake-place NAME ("hospital" means the first built-in site): she is there, always; no Location at all.
    private let fake: String?
    private var fence = Geofence(sites: HospitalSites.builtIn)
    private var manager: CLLocationManager?
    private var timer: Timer?
    private var lastFix: CLLocation?
    private var loggedFirstFix = false
    private var loggedDenied = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private let io = DispatchQueue(label: "ca.loulou.places.io", qos: .utility)

    init(fake: String? = nil) {
        self.fake = fake == "hospital" ? HospitalSites.builtIn[0].name : fake
    }

    func start() {
        if let f = fake { Log.write("place: fake"); set(f); return }

        // places.txt is in ~/Documents: read off the main thread (macOS can hold open() behind a prompt there).
        io.async { [weak self] in
            guard let text = try? String(contentsOf: HospitalSites.fileURL, encoding: .utf8) else { return }
            let extra = HospitalSites.parse(text)
            DispatchQueue.main.async {
                guard let self else { return }
                self.fence.sites = HospitalSites.merge(HospitalSites.builtIn, extra)
                Log.write("place: \(self.fence.sites.count) sites (\(extra.count) from places.txt)")
                if let fix = self.lastFix { self.take(fix) }
            }
        }

        let m = CLLocationManager()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager = m

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observe(ws, name) { [weak self] _ in self?.timer?.invalidate(); self?.timer = nil }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observe(ws, name) { [weak self] _ in self?.resume() }
        }
        // The rest follows from the authorization callback, which CoreLocation sends right after the delegate is set.
    }

    func stop() {
        for (center, o) in observers { center.removeObserver(o) }
        observers = []
        timer?.invalidate(); timer = nil
        manager?.delegate = nil
        manager = nil
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping (Notification) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: body)))
    }

    /// macOS has only one "allowed" status (authorizedWhenInUse does not exist there).
    private var authorized: Bool { manager?.authorizationStatus == .authorizedAlways }

    /// A fix now, then one every 10 minutes (the timer only runs while the Mac is awake and allowed).
    private func resume() {
        guard authorized, let m = manager else { return }
        m.requestLocation()
        guard timer == nil else { return }
        let t = Timer(timeInterval: Self.fixEvery, repeats: true) { [weak self] _ in self?.manager?.requestLocation() }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .notDetermined:
            m.requestWhenInUseAuthorization()
        case .authorizedAlways:
            Log.write("place: location allowed")
            resume()
        default:
            timer?.invalidate(); timer = nil
            if !loggedDenied { loggedDenied = true; Log.write("place: location not allowed (status \(m.authorizationStatus.rawValue))") }
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let fix = locations.last { take(fix) }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        // kCLErrorLocationUnknown (no Wi-Fi around, say) is routine: the next fix simply tries again.
        let code = (error as NSError).code
        if code != CLError.locationUnknown.rawValue { Log.write("place: fix failed (\(code))") }
    }

    private func take(_ fix: CLLocation) {
        lastFix = fix
        if !loggedFirstFix {
            loggedFirstFix = true
            Log.write(String(format: "place: first fix, +-%.0f m", fix.horizontalAccuracy))
        }
        if fence.update(lat: fix.coordinate.latitude, lon: fix.coordinate.longitude, accuracy: fix.horizontalAccuracy) {
            set(fence.inside?.name)
        }
    }

    private func set(_ name: String?) {
        guard name != current else { return }
        Log.write(name.map { "place: at \($0)" } ?? "place: left \(current ?? "?")")
        current = name
        onPlace?(name)
    }
}
