import Cocoa
import CryptoKit

// ===========================================================================
// NoteFetcher -- notes from Ahmad.
//
// He edits a secret GitHub gist; the app reads its raw text at launch, on
// wake/unlock and every minute while the screen is on (an ETag makes an
// unchanged note a tiny 304). Lines starting with '#' are his own reminders and
// never shown. A new note is "pending" for her next 3 greetings or 48 hours,
// whichever comes first; the last one is kept, so it still works offline.
//
// Never on the main thread: the network (URLSession's own queue). UserDefaults
// only, never ~/Documents. The log gets lengths and hashes, never the words.
// ===========================================================================

final class NoteFetcher {

    static let maxLength = 140
    static let showings = 3
    static let freshFor: TimeInterval = 48 * 3600
    static let every: TimeInterval = 60      // a note Ahmad writes reaches her within a minute; a 304 is 0 bytes, ~0.13 s

    /// A different note arrived (the doctor holds an envelope).
    var onNew: ((String) -> Void)?

    let url: URL
    var now: () -> Date = { Date() }
    var log: (String) -> Void = { Log.write($0) }
    /// The network, injectable for the preview: request in, (body, response, error) out on any queue.
    var load: (URLRequest, @escaping (Data?, HTTPURLResponse?, Error?) -> Void) -> Void = { req, done in
        NoteFetcher.session.dataTask(with: req) { d, r, e in done(d, r as? HTTPURLResponse, e) }.resume()
    }

    private let defaults: UserDefaults
    private var timer: Timer?
    private var inFlight = false
    /// A request that never came back (the lid closed under it) must not block the wake and unlock fetches: one
    /// older than 15 s is superseded, and its late answer is ignored.
    private var startedAt = Date.distantPast
    private var generation = 0
    private var lastErrorLog: Date?
    private var lastShown: Date?

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 15
        c.waitsForConnectivity = true      // on wake Wi-Fi takes a few seconds to come back: wait (up to 15 s), don't fail
        c.requestCachePolicy = .reloadIgnoringLocalCacheData     // the ETag below does the caching
        return URLSession(configuration: c)
    }()

    private enum Key {
        static let text = "noteText", hash = "noteHash", shown = "noteShown", arrived = "noteArrived", etag = "noteETag"
    }

    init(url: URL, defaults: UserDefaults = .standard) {
        self.url = url
        self.defaults = defaults
    }

    /// The last note received (kept across launches and offline); nil = no note.
    var text: String? { defaults.string(forKey: Key.text) }

    /// The note while it is new: shown in fewer than 3 greetings and less than 48 h old.
    var pending: String? {
        guard let t = text, let arrived = defaults.object(forKey: Key.arrived) as? Date,
              defaults.integer(forKey: Key.shown) < Self.showings,
              now().timeIntervalSince(arrived) < Self.freshFor else { return nil }
        return t
    }

    /// How many greetings have shown the current note.
    var shownCount: Int { defaults.integer(forKey: Key.shown) }

    /// A greeting showed the pending note. Wake, unlock and the screen coming on can each greet within seconds of
    /// one another; that is one return to the laptop, so calls within a minute count once.
    func markShown() {
        guard pending != nil, lastShown.map({ now().timeIntervalSince($0) >= 60 }) ?? true else { return }
        lastShown = now()
        let n = defaults.integer(forKey: Key.shown) + 1
        defaults.set(n, forKey: Key.shown)
        log("note: shown \(n) of \(Self.showings)")
    }

    // MARK: - text

    /// What she sees: no '#' lines, whitespace collapsed, at most 140 characters (cut at a word, with an ellipsis).
    static func parse(_ raw: String) -> String? {
        let kept = raw.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: " ")
        let words = kept.split(whereSeparator: { $0.isWhitespace })
        guard !words.isEmpty else { return nil }
        let s = words.joined(separator: " ")
        guard s.count > maxLength else { return s }
        // The last space within 140 ends at most 139 characters of whole words, leaving room for the ellipsis.
        let cut = s.prefix(maxLength)
        let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut.dropLast()
        return String(word) + "…"
    }

    /// Stable across launches (Swift's own hashValue is not).
    static func identity(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// A fetched body, on the main thread. A different note becomes the new pending one; the same text is
    /// never announced twice; an empty gist means no note.
    func receive(raw: String) {
        guard let note = Self.parse(raw) else {
            if text != nil { log("note: cleared") }
            for k in [Key.text, Key.hash, Key.shown, Key.arrived] { defaults.removeObject(forKey: k) }
            return
        }
        let id = Self.identity(note)
        guard id != defaults.string(forKey: Key.hash) else { return }
        defaults.set(note, forKey: Key.text)
        defaults.set(id, forKey: Key.hash)
        defaults.set(0, forKey: Key.shown)
        defaults.set(now(), forKey: Key.arrived)
        lastShown = nil                                         // a new note's first greeting always counts
        log("note: new (\(note.count) chars, \(id))")
        onNew?(note)
    }

    // MARK: - fetching

    /// Fetches now, on every wake and unlock, and every minute while the screen is on.
    func start() {
        fetch(reason: "launch")
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.fetch(reason: "wake") }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in self?.fetch(reason: "unlock") }
        let t = Timer(timeInterval: Self.every, repeats: true) { [weak self] _ in
            guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
            self?.fetch(reason: "timer")
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func fetch(reason: String) {
        guard !inFlight || now().timeIntervalSince(startedAt) > 15 else { return }
        inFlight = true
        startedAt = now()
        generation += 1
        let g = generation
        // GitHub's file server keeps a copy for up to 5 min (max-age=300); a unique query always reaches the latest
        // note (the ETag still turns an unchanged one into an empty 304). Measured 2026-10-21.
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = parts?.queryItems ?? []
        parts?.queryItems = items + [URLQueryItem(name: "t", value: String(Int(now().timeIntervalSince1970)))]
        var req = URLRequest(url: parts?.url ?? url)
        if text != nil, let tag = defaults.string(forKey: Key.etag) { req.setValue(tag, forHTTPHeaderField: "If-None-Match") }
        load(req) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self, self.generation == g else { return }      // superseded: a newer fetch owns the answer
                self.finish(reason, data, response, error)
            }
        }
    }

    private func finish(_ reason: String, _ data: Data?, _ response: HTTPURLResponse?, _ error: Error?) {
        inFlight = false
        switch response?.statusCode {
        case 304?:
            return
        case 200?:
            if let body = data.flatMap({ String(data: $0, encoding: .utf8) }) {
                defaults.set(response?.value(forHTTPHeaderField: "ETag"), forKey: Key.etag)
                receive(raw: body)
                return
            }
        default: break
        }
        // Offline (Beirut's power and network come and go): keep the cached note, say so at most once an hour.
        if lastErrorLog.map({ now().timeIntervalSince($0) >= 3600 }) ?? true {
            lastErrorLog = now()
            let why = error.map { ($0 as NSError).code == NSURLErrorTimedOut ? "timed out" : "offline" }
                ?? "HTTP \(response?.statusCode ?? 0)"
            log("note: fetch failed on \(reason) (\(why)), keeping the cached note")
        }
    }

    /// For real-bar tests: as if this text had just been fetched.
    func simulate(_ raw: String) {
        log("note: simulating a fetched note")
        receive(raw: raw)
    }
}
