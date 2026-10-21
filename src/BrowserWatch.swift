import Cocoa

// ===========================================================================
// BrowserWatch
//
// What kind of page is she looking at: study (UpToDate, Amboss...), video
// (YouTube, Netflix...), social (Instagram, TikTok...) or anything else. The
// focus guardian and the doctor's study-along / popcorn react to it.
//
// Only while Safari or Chrome is FRONTMOST is the front tab's URL read, over
// Apple Events, on activation and every 4 s; with any other app in front,
// asleep or locked, nothing runs at all. The URL is classified the moment it
// arrives and dropped: only the category is kept, passed on and logged.
// ===========================================================================

enum PageKind: String {
    case study, video, social, other

    /// What the focus guardian frowns at.
    var isDistraction: Bool { self == .social || self == .video }
}

enum PageClassifier {

    // Registrable domains (or a deeper host where the domain is shared, like
    // ncbi.nlm.nih.gov); every subdomain of one counts too.
    static let study = [
        "uptodate.com", "amboss.com", "osmosis.org", "medscape.com", "ncbi.nlm.nih.gov", "pubmed.gov",
        "lecturio.com", "boardsbeyond.com", "sketchy.com", "uworld.com", "quizlet.com", "ankiweb.net",
        "statpearls.com", "radiopaedia.org", "geekymedics.com", "teachmeanatomy.info", "lau.blackboard.com",
    ]
    static let video = [
        "youtube.com", "youtu.be", "netflix.com", "shahid.mbc.net", "osnplus.com", "primevideo.com",
        "disneyplus.com", "twitch.tv",
    ]
    static let social = [
        "instagram.com", "tiktok.com", "facebook.com", "fb.com", "x.com", "twitter.com", "reddit.com",
        "snapchat.com", "pinterest.com", "threads.net", "threads.com",
    ]
    /// LAU's own learning platforms live under lau.edu.lb (moodle.lau.edu.lb, blackboard.lau.edu.lb...);
    /// the rest of lau.edu.lb (news, admissions) is not studying.
    static let lauLearning: Set<String> = ["moodle", "blackboard", "elearning", "learn", "lms"]

    static func kind(of url: String) -> PageKind {
        guard let c = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = c.scheme?.lowercased(), scheme == "https" || scheme == "http",
              var host = c.host?.lowercased(), !host.isEmpty
        else { return .other }
        if host.hasSuffix(".") { host.removeLast() }      // "youtube.com." is the same host
        return kind(host: host)
    }

    static func kind(host: String) -> PageKind {
        if study.contains(where: { host.isUnder($0) }) { return .study }
        if host.isUnder("lau.edu.lb"), host.split(separator: ".").dropLast(3).contains(where: { lauLearning.contains(String($0)) }) {
            return .study
        }
        if video.contains(where: { host.isUnder($0) }) { return .video }
        if social.contains(where: { host.isUnder($0) }) { return .social }
        return .other
    }
}

private extension String {
    /// The domain itself or one of its subdomains: m.youtube.com yes; notyoutube.com and youtube.com.evil.io no.
    func isUnder(_ domain: String) -> Bool { self == domain || hasSuffix("." + domain) }
}

final class BrowserWatch {

    /// Browsers she might use, by bundle id, and how to ask each for its front tab. Nothing else is ever asked.
    static let browsers: [String: (name: String, script: String)] = {
        // `if ... is running` closes the gap between our running check and the event: a `tell` to a browser
        // that quit in between would launch it again.
        func safari(_ id: String) -> String {
            "if application id \"\(id)\" is running then tell application id \"\(id)\" to get URL of current tab of front window"
        }
        func chrome(_ id: String) -> String {
            "if application id \"\(id)\" is running then tell application id \"\(id)\" to get URL of active tab of front window"
        }
        var b: [String: (name: String, script: String)] = [:]
        b["com.apple.Safari"] = ("Safari", safari("com.apple.Safari"))
        for (id, name) in [("com.google.Chrome", "Chrome"), ("com.google.Chrome.beta", "Chrome Beta"),
                           ("com.google.Chrome.canary", "Chrome Canary")] {
            b[id] = (name, chrome(id))
        }
        return b
    }()

    /// The page in front right now (.other whenever no browser is in front).
    private(set) var current: PageKind = .other
    var isDistraction: Bool { current.isDistraction }
    /// Called on the main thread, only when the category changes.
    var onPage: ((PageKind) -> Void)?

    /// --fake-page: pretend this page is in front, always; no Apple Events at all.
    private let fake: PageKind?

    /// NSAppleScript blocks until the browser answers (or until she answers the Automation prompt, the first
    /// time), so it never runs on the main thread. The compiled scripts live on this queue only.
    private let queue = DispatchQueue(label: "ca.loulou.browser.ae", qos: .utility)
    private var compiled: [String: NSAppleScript] = [:]

    private var front: String?            // bundle id of the browser in front, if one is
    private var generation = 0            // bumped on every front-app change: answers from before are stale
    private var busy = false              // one read in flight at a time (the first one may sit behind a prompt)
    private var sleeping = false, screenOff = false, locked = false
    private var timer: Timer?
    private var deniedUntil: [String: Date] = [:]
    private var deniedLogged: Set<String> = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    static let pollEvery: TimeInterval = 4
    static let deniedBackoff: TimeInterval = 600

    init(fake: PageKind? = nil) { self.fake = fake }

    func start() {
        if let f = fake { Log.write("browser: fake page \(f.rawValue)"); show(f); return }
        let ws = NSWorkspace.shared.notificationCenter, dist = DistributedNotificationCenter.default()
        observe(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] note in
            self?.frontChanged(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        // Three separate reasons to rest: the screen wakes (didWake, screensDidWake) to the LOCK screen, so one
        // flag cleared by any wake would poll the browser behind it until she unlocks.
        let rest: [(NotificationCenter, Notification.Name, ReferenceWritableKeyPath<BrowserWatch, Bool>, Bool)] = [
            (ws, NSWorkspace.willSleepNotification, \.sleeping, true), (ws, NSWorkspace.didWakeNotification, \.sleeping, false),
            (ws, NSWorkspace.screensDidSleepNotification, \.screenOff, true), (ws, NSWorkspace.screensDidWakeNotification, \.screenOff, false),
            (dist, Notification.Name("com.apple.screenIsLocked"), \.locked, true),
            (dist, Notification.Name("com.apple.screenIsUnlocked"), \.locked, false),
        ]
        for (center, name, flag, value) in rest {
            observe(center, name) { [weak self] _ in
                guard let self, self[keyPath: flag] != value else { return }
                self[keyPath: flag] = value
                self.frontChanged(NSWorkspace.shared.frontmostApplication)
            }
        }
        frontChanged(NSWorkspace.shared.frontmostApplication)
    }

    func stop() {
        for (center, o) in observers { center.removeObserver(o) }
        observers = []
        timer?.invalidate(); timer = nil
        generation += 1
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping (Notification) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: body)))
    }

    /// Polls only while a browser is in front and the screen is on; otherwise there is no timer at all.
    private func frontChanged(_ app: NSRunningApplication?) {
        generation += 1
        timer?.invalidate(); timer = nil
        front = app?.bundleIdentifier.flatMap { Self.browsers[$0] == nil ? nil : $0 }
        guard front != nil, !sleeping, !screenOff, !locked else { show(.other); return }
        poll()
        let t = Timer(timeInterval: Self.pollEvery, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        guard let id = front, !busy, let browser = Self.browsers[id] else { return }
        if let until = deniedUntil[id], until > Date() { return }
        // Never launch a browser (see the scripts above).
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return }
        busy = true
        let gen = generation
        queue.async { [weak self] in
            guard let self else { return }
            let answer = self.read(id, browser.script)
            DispatchQueue.main.async { self.busy = false; self.received(answer, from: id, generation: gen) }
        }
    }

    /// On `queue`: the front tab's URL, or the Apple Event error number.
    private func read(_ id: String, _ source: String) -> (url: String?, error: Int?) {
        let script = compiled[id] ?? NSAppleScript(source: source)!
        compiled[id] = script
        var info: NSDictionary?
        let result = script.executeAndReturnError(&info)
        if let info { return (nil, info[NSAppleScript.errorNumber] as? Int ?? -1) }
        return (result.stringValue, nil)
    }

    private func received(_ answer: (url: String?, error: Int?), from id: String, generation gen: Int) {
        guard gen == generation else { return }
        switch answer.error {
        case nil:
            show(answer.url.map(PageClassifier.kind(of:)) ?? .other)
        case .some(-1743), .some(-1744):
            // Automation not allowed (or not yet answered and not askable). Ask again in 10 minutes, quietly.
            deniedUntil[id] = Date().addingTimeInterval(Self.deniedBackoff)
            if deniedLogged.insert(id).inserted {
                Log.write("browser: not allowed to read \(Self.browsers[id]?.name ?? id) (Automation), retrying every 10 min")
            }
            show(.other)
        default:
            // -1728 no window, -600/-609 it just quit, -1712 too busy to answer: nothing to look at.
            show(.other)
        }
    }

    /// Sets the category; logs and calls back only on a change.
    func show(_ kind: PageKind) {
        guard kind != current else { return }
        current = kind
        Log.write("browser: page \(kind.rawValue)")
        onPage?(kind)
    }
}
