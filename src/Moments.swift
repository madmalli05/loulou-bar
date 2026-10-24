import Cocoa

// ===========================================================================
// Moments: a few seconds where the whole bar is a show (placement 1, like the disco), then the bar she had comes back.
// A moment answers something she did or something that happened (Ahmad's note lands, a screenshot, the charger),
// and it never gets in her way: main.swift only plays one when nobody is using the bar (BarActivity), and a tap
// anywhere on it ends it at once.
//
// Each scene is one view conforming to MomentScene. The host (main.swift) makes it with its plain `Type()`
// initializer, sizes it to the bar, calls play(), and takes the bar back when `done` comes (or on a tap).
// ===========================================================================

/// A full-bar moment's view: an NSButton subclass (so a tap reaches it), drawn top-down, with no timer before play()
/// or after it ends.
protocol MomentScene: AnyObject {
    /// Starts the show. `done` is called exactly once, when it ends by itself (never after stop()).
    func play(_ done: @escaping () -> Void)
    /// Ends it now (her tap, a greeting, the bar taken away): no `done`, no timer left running.
    func stop()
    /// Frames drawn so far: the proof on the real bar that it is on screen.
    var framesDrawn: Int { get }
    /// A tap anywhere on it (the host ends the moment).
    var onTap: (() -> Void)? { get set }
    /// A haptic on the trackpad: true firm, false light.
    var onHaptic: ((Bool) -> Void)? { get set }
}

typealias MomentView = NSView & MomentScene

/// What is wrong with a view that has to take her taps, as the app built it, or nil if it is ready. A Touch Bar view
/// takes taps only as an NSButton whose action does the work: v1.38's Heartbeat was built through the plain init()
/// every NSButton inherits, never ran its own setup, had no action, and stranded her at placement 1. Every view the
/// app puts on the whole bar goes through this, and every preview builds its views the way the app does.
func tapViewWiringProblem(_ v: NSView) -> String? {
    guard let b = v as? NSButton else { return "not a button (a plain view never gets Touch Bar taps)" }
    if b.action == nil { return "no action (its setup never ran)" }
    if b.target !== b { return "its action goes elsewhere" }
    if b.isBordered { return "still the system's bordered button (its setup never ran)" }
    if !b.wantsLayer { return "no layer (its setup never ran)" }
    return nil
}

/// A moment that shows a picture handed over later (the snap's polaroid gets her screenshot ~5 s after the flash).
protocol ShowsImage: AnyObject {
    func show(image: CGImage?)
}

/// The secret words (MomentWords.swift), in the matcher's own spelling (repeated letters once, digits as #), and which
/// show a finished word starts.
private let secretWordShows: [String: WordShow] = {
    var d: [String: WordShow] = [:]
    for show in WordShow.allCases {
        for t in show.triggers {
            let k = SecretWordMatcher.normal(String(WordShow.normalized(t).map { $0.isNumber ? "#" : $0 }))
            d[k] = show
        }
    }
    return d
}()
func secretWordTriggers() -> [String] { Array(secretWordShows.keys) }
func secretWordShow(for word: String) -> String? { secretWordShows[word]?.rawValue }

/// Ahmad's note as it is now (main.swift sets this: the plane reads it when it plays, never a stale copy).
var currentNoteForPlane: () -> String? = { nil }

/// Whether this build has a scene for the moment (a moment without one is never queued: no empty bar, ever).
func momentAvailable(_ r: MomentRequest) -> Bool {
    switch r {
    case .plane, .snap, .surge, .fullCharge, .codeBlue, .independence, .birthday, .newYear, .familyLunch,
         .familyDabke, .goodNight, .mountainTrip: return true
    case .word(let w): return WordShow(rawValue: w) != nil
    }
}

/// The scene for a moment, made the way the app always makes views: its plain init(). Filled in as the scenes land.
func makeMomentView(_ r: MomentRequest) -> MomentView? {
    switch r {
    case .plane(let test):
        guard let message = test ?? currentNoteForPlane() else { return nil }
        let v = PlaneNoteScene()
        v.message = message
        return v
    case .snap:
        return SnapScene()
    case .surge:
        let v = PowerSurgeScene()
        v.percent = PowerMonitor.read().percent
        return v
    case .fullCharge:
        return FullChargeScene()
    case .codeBlue(let percent):
        let v = CodeBlueCableScene()
        v.percent = percent
        return v
    case .word(let w):
        guard let show = WordShow(rawValue: w) else { return nil }
        let v = WordScene()
        v.show = show
        return v
    case .independence:
        return IndependenceScene()
    case .birthday:
        let v = BirthdayScene()
        v.note = UserDefaults.standard.string(forKey: "birthdayNote")    // a line from Ahmad, if he left one
        return v
    case .newYear(let year, let countdown):
        let v = NewYearScene()
        v.year = year
        v.countdown = countdown
        return v
    case .familyLunch:
        return SundayLunchScene()
    case .familyDabke(let sessions):
        let v = FamilyDabkeScene()
        v.sessions = sessions
        return v
    case .goodNight:
        return GoodNightScene()
    case .mountainTrip:
        return MountainTripScene()
    }
}
