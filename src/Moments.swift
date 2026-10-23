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

/// The secret words, and which show a finished word starts (filled in from the words scene).
func secretWordTriggers() -> [String] { [] }
func secretWordShow(for word: String) -> String? { nil }

/// Whether this build has a scene for the moment (a moment without one is never queued: no empty bar, ever).
func momentAvailable(_ r: MomentRequest) -> Bool {
    switch r {
    case .plane: return true
    case .snap, .surge, .fullCharge, .codeBlue, .word, .independence, .birthday, .newYear: return false
    }
}

/// The scene for a moment, made the way the app always makes views: its plain init(). Filled in as the scenes land.
func makeMomentView(_ r: MomentRequest) -> MomentView? {
    switch r {
    case .plane(let message):
        let v = PlaneNoteScene()
        v.message = message
        return v
    case .snap, .surge, .fullCharge, .codeBlue, .word, .independence, .birthday, .newYear: return nil
    }
}
