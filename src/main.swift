import Cocoa

// ===========================================================================
// LoulouBar — Phase 1
//   Control Strip pill -> tap -> full-width bar with mode switcher.
//   STUDY: the strip IS the pomodoro.   LIFE: power + clock + greeting.
//   Greeting fires on wake/unlock/login, then hands the app region back.
// ===========================================================================


let kTrayItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.tray")
let kModeItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.mode")
let kPomoBar   = NSTouchBarItem.Identifier("ca.loulou.touchbar.pomobar")
let kPomoBtn   = NSTouchBarItem.Identifier("ca.loulou.touchbar.pomobtn")
let kPowerItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.power")
let kSkyItem   = NSTouchBarItem.Identifier("ca.loulou.touchbar.sky")
let kGameItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.game")
let kHelixItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.helix")
/// The house/hospital idle screens, full bar (placement 1, like a moment): the helix stays beside the Control Strip
/// (it is a thin strip, not a dense scene), but a scene that is meant to fill the bar should actually fill it.
let kIdleFullItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.idlefull")
let kQuizItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.quiz")
let kGreetItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.greet")
let kHorizonItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.horizon")
let kWeightItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.weight")
let kDoseItem   = NSTouchBarItem.Identifier("ca.loulou.touchbar.dose")
let kLabsItem   = NSTouchBarItem.Identifier("ca.loulou.touchbar.labs")
let kLabRange   = NSTouchBarItem.Identifier("ca.loulou.touchbar.labrange")
let kECGItem   = NSTouchBarItem.Identifier("ca.loulou.touchbar.ecg")
let kSoonItem  = NSTouchBarItem.Identifier("ca.loulou.touchbar.soon")
let kCloseItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.close")
let kTransitionItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.transition")
let kDiscoItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.disco")
let kGameMenuItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.gamemenu")
let kGameBackItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.gameback")
let kFullGameItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.fullgame")
let kMomentItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.moment")
let kExploreMenuItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.exploremenu")
let kBreatheItem = NSTouchBarItem.Identifier("ca.loulou.touchbar.breathe")

let kPlacement: Int64 = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--placement"), i + 1 < a.count, let v = Int64(a[i + 1]) { return v }
    return 0
}()

let kGreetSeconds: TimeInterval = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--greet-seconds"), i + 1 < a.count, let v = Double(a[i + 1]) { return v }
    return 6
}()

/// A wake-up after she has been away this long gets the defibrillator greeting.
/// --away-seconds shortens it, so the real wake path can be tested with the lid shut for half a minute.
let kAwayThreshold: TimeInterval = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--away-seconds"), i + 1 < a.count, let v = Double(a[i + 1]) { return v }
    return 3 * 3600
}()

/// --greet-slow N stretches the whole greeting N times, to watch it properly while testing.
let kGreetSlow: Double = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--greet-slow"), i + 1 < a.count, let v = Double(a[i + 1]), v >= 1, v <= 6 { return v }
    return 1
}()

/// Mug Run (🎮) is a normal mode since v1.18 (Ahmad played it on the real bar: fair, responsive, set up very well).
/// `--no-game` hides it; `--game`, from the test phase, is accepted and ignored.
let kGame = !CommandLine.arguments.contains("--no-game")

/// The lab range quiz (🧠) is a normal mode since v1.21 (Ahmad played it on the real bar: "works perfectly").
/// `--no-quiz` hides it; `--quiz`, from the test phase, is accepted and ignored.
let kQuiz = !CommandLine.arguments.contains("--no-quiz")

/// The DNA helix idle screen (default since v1.19): leave the open bar untouched for a while (no session or game
/// running) and it settles into a slowly turning helix; a tap replicates it, then the bar wakes.
/// `--no-idle-helix` turns it off; `--idle-helix`, from the test phase, is accepted and ignored.
let kIdleHelix = !CommandLine.arguments.contains("--no-idle-helix")
/// --idle-seconds N: how long untouched before the helix appears (default 45; short for testing).
let kIdleSeconds: TimeInterval = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--idle-seconds"), i + 1 < a.count, let v = Double(a[i + 1]), v >= 3 { return v }
    return 45
}()

/// What the idle screen can show. With --family it rotates (the helix the rarest of the three) unless she has pinned
/// one; a long press on the idle screen itself cycles to the next and pins it (a quick tap still just wakes the bar).
enum IdleScreenKind: String, CaseIterable {
    case auto, helix, house, hospital

    /// Rotation when nothing is pinned: house and hospital turn about, the helix only one turn in five.
    static let autoCycle: [IdleScreenKind] = [.house, .hospital, .house, .hospital, .helix]

    var next: IdleScreenKind {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// The mug wardrobe (default since v1.23; Ahmad tried it on the real bar: "works very well"): tap the mug on the
/// pomodoro bar to change its outfit (glasses, headphones, scrub cap, surgeon, stethoscope, graduation cap); it wears
/// it in the greeting and in Mug Run too, remembered across launches. `--no-wardrobe` turns it off (the mug wears
/// nothing and a tap anywhere starts or stops a session); `--wardrobe`, from the test phase, is accepted and ignored.
let kWardrobe = !CommandLine.arguments.contains("--no-wardrobe")

/// --notes: Ahmad's notes. He edits a secret gist; the app fetches it (launch, wake, unlock, every minute) and the
/// next greetings show it as a line after the greeting ("💌  Ahmad: ..."), for 3 greetings or 48 hours. The doctor
/// carries an envelope until a greeting has shown it, and tapping her then opens it. Default since v1.25 (Ahmad:
/// "works perfectly"); `--no-notes` turns it off, `--notes` from the test phase is accepted and ignored.
let kNotes = !CommandLine.arguments.contains("--no-notes")
/// --keys: the bar reacts to her typing (Input Monitoring, asked once; kinds of keys only, never what she types).
/// The doctor types at her desk while she types, facepalms at a burst of deletes, gives a thumbs-up when a long
/// message goes and a green "saved" tick on cmd-S; the battery monitor's line blips with every key and shows her
/// wpm; during a focus session the mug puffs steam with her keys, catches fire on a fast streak, winces at deletes,
/// winks at cmd-C, pops a copy of itself at cmd-V and shouts while caps lock is on.
/// Default since v1.27 (Ahmad: "amazing"); `--no-keys` turns it off (no tap, no prompt), `--keys` is ignored.
/// Granting Input Monitoring makes macOS "Quit & Reopen" the app WITHOUT its arguments: fine now that typing is the
/// default, but a test flag is lost that way (relaunch the test script after granting).
let kKeys = !CommandLine.arguments.contains("--no-keys")
/// --fake-typing N: 10 s after launch, types at N wpm for 30 s through the real path (testing without a keyboard).
let kFakeTyping: Double? = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--fake-typing"), i + 1 < a.count, let v = Double(a[i + 1]), v > 0 { return v }
    return nil
}()

/// --transition: switching modes plays a 0.4 s nerve impulse in the content area (Ahmad picked the neuron over the
/// ECG sweep): it jumps node to node along a myelinated axon and bursts at a synapse, then the new mode appears.
/// The mode slide stays put; a second switch within a second goes straight there. Default since v1.29 (Ahmad: "very
/// good", 20% faster); `--no-transition` turns it off, `--transition` is ignored. `--transition-style ecg` shows the
/// other style, `--transition-slow N` stretches it N times (1...8) to watch it.
let kTransition = !CommandLine.arguments.contains("--no-transition")
let kTransitionStyle: ModeTransitionArt.Style = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--transition-style"), i + 1 < a.count, let s = ModeTransitionArt.Style(rawValue: a[i + 1]) { return s }
    return .neuron
}()
/// --transition-demo: 15 s after launch, opens the bar and switches modes by itself every 2.5 s, then closes it,
/// so the transition can be checked from the log with nobody at the bar.
let kTransitionDemo = CommandLine.arguments.contains("--transition-demo")
let kTransitionSlow: Double = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--transition-slow"), i + 1 < a.count, let v = Double(a[i + 1]), v >= 1, v <= 8 { return v }
    return 1
}()

/// --headphones: when her Bluetooth headphones are the sound output (her black Sony WH-CH720N, or any; a speaker does
/// not count), the mug and the doctor put on black headphones, and take them off when they disconnect. Read from
/// CoreAudio: no permission. Her chosen outfit is never changed. Default since v1.31 (Ahmad tried it with his
/// AirPods: "amazing results"); `--no-headphones` turns it off, `--headphones` is ignored.
let kHeadphones = !CommandLine.arguments.contains("--no-headphones")
/// --fake-headphones: pretend they connect 20 s after launch and then disconnect and reconnect every 20 s (testing
/// without pairing any; real changes are ignored while it runs).
let kFakeHeadphones = CommandLine.arguments.contains("--fake-headphones")

/// --fortune: the Lebanese coffee-cup reading. When a focus session ends the bar says "☕ Tap the mug for your
/// fortune"; her first tap on the mug in that break turns it over onto a saucer ("Reading your cup…"), it comes back
/// up and the bar reads one of 86 fortunes for 6 s (no repeats until she has seen them all); later taps in the same
/// break change the outfit as usual.
/// SHELVED (v1.33): Ahmad loved it ("execution is perfect") but is not sure he wants it yet, so it ships in every
/// build switched OFF and comes back with one command, no rebuild: on her Mac `bash ~/Documents/loulou/fortune-on.sh`
/// (writes the `featureFortune` default and restarts the app; fortune-off.sh shelves it again). `--fortune` still
/// switches it on for a single run. The deck (UserDefaults mugFortuneDeck) carries on where it left off.
let kFortune = CommandLine.arguments.contains("--fortune") || UserDefaults.standard.bool(forKey: "featureFortune")

/// --disco: the easter egg. Five quick taps on the MUG (the secret button) take over the WHOLE Touch Bar (placement 1: the Control
/// Strip steps aside) for a 13 s show: a disco (the mug in shades and the doctor, lasers, equalisers, a mirror ball),
/// then a dabke (the doctor leads the mug and her wardrobe, holding hands: step, step, kick, STOMP), then fireworks,
/// with Ahmad's message ("Aywaaa la2ayte l kabse l serriye 🔒"). Then her bar comes back as it was. Not the doctor pill:
/// v1.34 counted five taps on her, but the first tap opens the bar and the next ones never reach her (Ahmad, on the
/// real bar). The first four taps dress the mug up as usual; the fifth starts the show and gives her back the outfit
/// she had. Default since v1.35 (Ahmad: "insanely amazing"); `--no-disco` turns it off, `--disco` is ignored.
let kDisco = !CommandLine.arguments.contains("--no-disco")
/// --disco-now: also start the show 15 s after launch (a log-only check on her bar, with nobody tapping).
let kDiscoNow = CommandLine.arguments.contains("--disco-now")

/// --bop: while sound plays (music, a video, a voice note), the doctor bops along with little music notes: standing,
/// nodding over her book, swaying with her coffee; never while treating a patient, and music late at night keeps her
/// up. From the same CoreAudio watcher as the headphones (no permission): on after 1.5 s of sound, off 3 s after it
/// stops. Default since v1.37 (Ahmad tried it on the real bar); `--no-bop` turns it off, `--bop` is ignored.
let kBop = !CommandLine.arguments.contains("--no-bop")
/// --fake-sound: pretend sound is playing from launch (testing without playing anything).
let kFakeSound = CommandLine.arguments.contains("--fake-sound")

/// --games: the 🎮 mode opens on a menu of games (GameMenu.swift). Mug Run plays right there, as it always has; the four
/// new ones -- Germ Smash, Lab Sort and Memory (Heartbeat was tried in v1.38 and dropped) -- take over the WHOLE bar like the disco (placement 1), each
/// with a ‹ on its left end that brings her back to the menu. Default since v1.39 (Ahmad: "the games play well");
/// `--no-games` brings back the old 🎮 (Mug Run only), `--games` is ignored.
let kGames = !CommandLine.arguments.contains("--no-games")
/// --games-demo: 15 s after launch, open the 🎮 bar and open every game by itself for a few seconds, then back to the
/// menu (a log-only check on her bar: each game drawn at the bar's width, and its way back). It leaves the tiles' NEW
/// badges and the last-played rim alone.
let kGamesDemo = kGames && CommandLine.arguments.contains("--games-demo")
/// The ✨ mode with things to explore on the whole bar (Anatomy's journeys through the body, a piano, a breathing
/// coach, Two Cities). A tap on the globe bar's little sky opens Two Cities; during a pomodoro break a 🫁 on the
/// pomodoro bar opens the breathing coach. Default since v1.44; `--no-explore` turns it off (`--explore` is ignored).
let kExplore = !CommandLine.arguments.contains("--no-explore")
/// Ambulance Dash on the 🎮 menu. Default since v1.44; `--no-ambulance` hides it (`--ambulance` is ignored).
let kAmbulance = !CommandLine.arguments.contains("--no-ambulance")
/// Baba, Mama, Ahmad, Loulou and Yasso on the bar. Coffee Rush, Manakish Bakery, Family Photo, Lunch and Mountains
/// join the 🎮 menu; Sunday lunch, the dabke, good night and the Friday mountain trip play themselves (with the
/// moments); the idle screen rotates between the DNA helix, the live family house and the hospital (helix the rarest)
/// and comes whenever nobody has touched the Touch Bar for 45 s, even with another app's bar up (Chrome's video
/// controls): a tap gives the bar back to that app. Default since v1.44; `--no-family` turns it all off (`--family`
/// is ignored).
let kFamily = !CommandLine.arguments.contains("--no-family")

/// Self-updates from GitHub Releases (Updater.swift): her login agent (never a test run started with `open -n`) checks
/// 2 min after launch, every 3 h and after a wake, and installs a verified release at a quiet moment; a watchdog puts
/// the previous version back if the new one is not healthy or crash-loops in its first 24 h awake (its launchd job is
/// permanent, made sure of at each launch of the login agent). `--no-update` turns the checks off, and so does
/// `defaults write ca.loulou.touchbar updatesPaused -bool YES` (read at every check, so NO resumes without a restart).
let kUpdate = !CommandLine.arguments.contains("--no-update")
/// When this process started (NSRunningApplication's launchDate is nil for a launchd agent): wall clock, and awake time.
let kLaunchedAt = Date()
let kLaunchedAwake = CACurrentMediaTime()

/// --probe-touches: every 15 s for 3 minutes, log what each way of hearing touches on the Touch Bar has heard
/// (BarTouchWatch: hid, mt, idle). Moments must never take the bar while anyone is touching it.
let kProbeTouches = CommandLine.arguments.contains("--probe-touches")

/// --moments: a few seconds where the whole bar answers something (Moments.swift, MomentTriggers.swift): Ahmad's plane
/// when his note lands, a camera flash and a polaroid of her own screenshot, lightning when the charger goes in, the
/// mug flexing at 100%, the doctor dragging a cable at 5%, secret words, Lebanon's Independence Day, her birthday, New
/// Year. NEVER while anyone is touching the bar (BarTouchWatch), on a call, on the lock screen or over something she
/// is using; a tap ends one at once; her bar comes back exactly as it was. Default since v1.44; `--no-moments` turns
/// them off (`--moments` is ignored).
let kMoments = !CommandLine.arguments.contains("--no-moments")
/// --moment-now <key>: also play that moment 15 s after launch (plane, snap, surge, fullcharge, codeblue, word-<show>,
/// independence, birthday, newyear, newyear-countdown), to see it on the real bar without waiting for the real thing.
let kMomentNow: String? = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--moment-now"), i + 1 < a.count { return a[i + 1] }
    return nil
}()

/// --fake-note "text": as if the gist had just said this (testing).
let kFakeNote: String? = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--fake-note"), i + 1 < a.count { return a[i + 1] }
    return nil
}()

/// The mode switcher is a horizontal slide (a scrubber, like the labs) since v1.19, so six modes stop crowding every
/// bar. `--classic-modes` brings back the old row of cells; `--scroll-modes`, from the test phase, is ignored.
let kScrollModes = !CommandLine.arguments.contains("--classic-modes")

/// --emoji-pill keeps the old emoji in the Control Strip pill instead of the doctor (she is the default since v1.16).
let kEmojiPill = CommandLine.arguments.contains("--emoji-pill")

/// --doctor-reel plays the doctor's whole reel on a loop instead of choosing (for demos and tests).
let kDoctorReel = CommandLine.arguments.contains("--doctor-reel")

/// The default: the doctor chooses what to do from what is happening (focus, break, low battery, night, wake-up),
/// and spends her free time mostly studying and listening to patients. (`--doctor-live`, from the test phase, is ignored.)
let kDoctorLive = !kEmojiPill && !kDoctorReel

/// --fake-hour N: the doctor's clock (her window, and sleeping at night), the house's and the hospital's own clocks,
/// and the greeting (the 🌍 bar's and the heartbeat's) pretend it is N o'clock today. For testing: see every time of
/// day without waiting for it.
let kFakeHour: Int? = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--fake-hour"), i + 1 < a.count, let v = Int(a[i + 1]), (0...23).contains(v) { return v }
    return nil
}()

/// Today, at `hour`, on the wall clock: for --fake-hour wherever a view takes a `date: () -> Date` of its own.
func fakeHourDate(_ hour: Int) -> Date {
    var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
    c.hour = hour; c.minute = 0; c.second = 0
    return Calendar.current.date(from: c) ?? Date()
}

/// --open-globe: 10 s after launch (once the bar is free), open her bar as a tap on the pill does and choose 🌍 on the
/// mode slide, so the globe bar's compact/classic check (GlobeBar.swift) shows in the log with nobody at the bar; with
/// --fake-hour N, for each greeting. Nothing at all without the flag.
let kOpenGlobe = CommandLine.arguments.contains("--open-globe")

/// --always-defib makes EVERY greeting (wake, unlock, login) the defibrillator one. For demos.
let kAlwaysDefib = CommandLine.arguments.contains("--always-defib")

/// --fake-battery N shows the monitor (and the mascot's sleepiness) as if the battery were N% and unplugged,
/// to see every rhythm on the real bar without draining her Mac. Display only: real transitions are still logged.
let kFakeBattery: Int? = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--fake-battery"), i + 1 < a.count, let v = Int(a[i + 1]), (1...100).contains(v) { return v }
    return nil
}()

/// --defib makes the first greeting after launch the defibrillator one, to look at it without waiting.
let kForceDefib = CommandLine.arguments.contains("--defib")

/// --fast shrinks the pomodoro to seconds so the fill and the end-of-phase
/// haptic can actually be observed during testing.
let kFast = CommandLine.arguments.contains("--fast")

/// Right-align the weight to a constant 3-character width using FIGURE SPACE
/// (U+2007), which renders exactly as wide as a digit.
///
/// Why this matters: NSSliderTouchBarItem sizes itself around its label, so
/// "99 kg" -> "101 kg" grew the whole item by one character and pushed the
/// dose readout off the right edge of the bar. Padding keeps the width fixed
/// across the entire 2-150 kg range.
func weightLabel(_ kg: Double) -> String {
    let n = Int(kg.rounded())
    let digits = "\(n)"
    let pad = String(repeating: "\u{2007}", count: max(0, 3 - digits.count))
    return "\(pad)\(digits) kg"
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate {

    private var trayItem: NSCustomTouchBarItem!
    private var trayButton: NSButton!
    private var doctorPill: DoctorPill?
    /// Ahmad's notes: a secret gist on his GitHub (lines starting with # are instructions to him, not shown).
    private let notes = NoteFetcher(url: URL(string: "https://gist.githubusercontent.com/madmalli05/a46d6f9a6da622f6b61ed8f70d57a541/raw/loulou-note.txt")!)
    /// Lines that follow the greeting (Ahmad's note). Built by greet(), read by makeItem.
    private var greetMessages: [String] = []
    /// This greeting carries Ahmad's note: count it as read once its line is actually on screen.
    private var greetHasNote = false
    /// The one line of a heads-up (Ahmad's note on its own), when greetStyle == .headsUp.
    private var headsUpLine = ""
    /// When the last greeting started: a note that lands just after it (the fetch on wake loses the race with the
    /// greeting) is shown at once instead of waiting hours for the next one.
    private var lastGreetAt = Date.distantPast
    /// A note arrived while a greeting was on screen: show it when that greeting ends.
    private var noteAfterGreeting = false
    /// When the greeting or heads-up on screen ends, her mode's bar opens (she reached for it) instead of closing.
    private var reopenAfterGreeting = false
    /// Her typing (--keys): kinds and rhythm only, never what she types. A stored property: the tap holds it unretained.
    private let keys = KeyWatch()
    /// The last key that typed something: the doctor sits down to type while it is recent.
    private var lastKeyAt = Date.distantPast
    /// Caps lock as last reported (macOS can repeat it when caps lock switches the input source).
    private var capsOn = false
    /// A fast typing streak is on (the mug's fire is kept alight by her keys until it cools).
    private var keysOnFire = false
    /// The mode transition (--transition): ONE view, started from selectMode, so its completion always arrives (a
    /// view started in makeItem may never be asked for again -- v1.11's defibrillator trap -- and the bar would be
    /// left showing the transition).
    private lazy var transitionView: ModeTransitionView = {
        let v = ModeTransitionView()
        v.style = kTransitionStyle
        v.translatesAutoresizingMaskIntoConstraints = false
        transitionWidth = v.widthAnchor.constraint(equalToConstant: transitionRoom)
        transitionWidth?.isActive = true
        v.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return v
    }()
    /// The transition's width. v1.28 asked for 560 pt and the Touch Bar silently left it out (0 frames drawn): an
    /// item that does not fit beside the mode slide and the close box is not shown at all. It starts at the quiz's
    /// 374 pt (which fits) and is then set to the room measured on her bar (measureRoom).
    private var transitionWidth: NSLayoutConstraint?
    private var transitionRoom: CGFloat = 374
    /// The close box (to measure the room to its left).
    private weak var closeButton: NSButton?
    /// Her sound output (--headphones): Bluetooth headphones on or off.
    private let audio = AudioWatch()
    private var headphonesOn = false
    private var fakeHeadphonesTimer: Timer?
    /// Touches anywhere on the Touch Bar (moments wait for its hands-off), and the probe's timer.
    private let barTouches = BarTouchWatch()
    private var probeTimer: Timer?
    /// Moments (--moments): the queue, the one on the bar, and what the bar goes back to after it.
    private enum MomentReturn: String { case closed, bar, idle }
    private var momentQueue: [(request: MomentRequest, since: Date)] = []
    private var showingMoment: MomentRequest?
    private var momentView: MomentView?
    private var momentWidth: NSLayoutConstraint?
    private var momentReturn = MomentReturn.closed
    private var momentStartedAt = Date.distantPast
    private var momentLastPlayed: [String: Date] = [:]
    private var momentWaitLogged: String?
    private var screenLocked = false
    private let power = PowerWatch()
    private let screenshots = ScreenshotWatch()
    private var snapImage: CGImage?
    private var secretWords = SecretWordMatcher(words: [])
    private var codeBlueArmed = true
    /// A camera on means a call: no moment then. A stored property (CoreMediaIO holds its listeners unretained).
    private let callCamera = CameraWatch()
    /// Self-updates (Updater.swift): checks and installs in her login agent only; a test run only proves a
    /// just-installed version healthy.
    private var updater: Updater?
    /// The easter egg (--disco): the last taps on the mug (within 2 s), each with what it wore just before.
    private var mugTaps: [(t: CFTimeInterval, before: MugOutfit)] = []
    private var discoView: DiscoView?
    private var showingDisco = false
    private var discoWidth: NSLayoutConstraint?
    /// When she last switched modes: a second switch within a second goes straight there (she is flicking through).
    private var lastModeSwitch = Date.distantPast
    /// The game menu (--games). Mug Run picked from it plays in the 🎮 bar itself until the ‹, a mode switch or ✕.
    private var gameMenu: GameMenuView?
    /// The helix waits kIdleSeconds from here too (a pomodoro or a game just ended): not a touch of hers.
    private var idleClockFrom = Date()
    /// The display is asleep: nothing full-bar runs (a piano's audio engine included).
    private var displayAsleep = false
    /// The last tick a plane's bar was still on screen (how long her note was really there).
    private var planeSeenUntil = Date.distantPast
    /// A pomodoro break is on (--explore: the pomodoro bar then offers the breathing coach).
    private var breakShown = false
    private var playingMugRun = false
    /// The game that has the whole bar (--games), its view, its width and when it came up.
    private var fullGame: GameKind?
    private var fullGameView: BarGameView?
    private var fullGameWidth: NSLayoutConstraint?
    private var fullGameSince = Date.distantPast
    /// The mode she was in before the self-test (--games-demo) borrowed the 🎮 bar.
    private var demoReturnMode: Mode = .study
    private var doctorLowBattery = false
    private var doctorTicks = 0
    private var trayWidth: NSLayoutConstraint!

    private var fullBar: NSTouchBar?
    private var isPresented = false
    private var mode: Mode = .study

    private let pomo = PomodoroEngine()
    private let deadlines = DeadlineStore()
    private var horizonView: HorizonView?
    private var ecgView: ECGGreetingView?
    /// Which greeting the bar being built should play. Set by greet() before the bar is made; the item
    /// reads it when it is created. Exactly one place starts the animation (see makeItem), so the style
    /// can never be overwritten by a second play() with the default style (v1.11's defibrillator was).
    private var greetStyle: ECGGreetingView.Style = .welcome
    /// The greeting is a moment, not a mode: full-width ECG, no switcher,
    /// no close box. It plays, then hands the app region straight back.
    private var showingGreeting = false
    private var doseView: DoseView?
    private var labScrubber: LabScrubber?
    private var labRangeField: NSTextField?
    private var weightSlider: NSSliderTouchBarItem?
    private var pomoView: PomodoroView?
    private var powerView: PowerMonitorView?
    /// When refresh() last ran. It only runs while the bar is open, so a long gap means any mains flip it
    /// notices is old news: no OFF GRID flash for a cut that happened while the bar was closed.
    private var lastRefresh = Date.distantPast
    private var skyView: SkyView?
    private var gameView: MugRunView?
    private var modeScrubber: ModeScrubber?
    /// What the bar showed lately, for the 🐞 bug marks (BugMark.swift): in memory only, never written by itself.
    private var barHistory = BarHistory()
    private var helixView: HelixView?
    private var houseIdleView: FamilyHouseView?
    private var hospitalIdleView: HospitalView?
    /// Which idle screen is up right now (picked when checkIdle() opens it; .helix when --family is off).
    private var currentIdleKind: IdleScreenKind = .helix
    /// The idle screen took the bar from another app or the Control Strip (her own bar was not up): a tap gives it back.
    private var idleTookBar = false
    /// When the idle screen's bar was last opened (the system needs a moment before isVisible is true).
    private var idleOpenedAt = Date.distantPast
    private var watchersStarted = false
    /// The idle screen (the DNA helix, or with --family the house or the hospital) is showing instead of the mode's bar.
    private var showingIdle = false
    /// When she last touched anything on the bar: the idle screen waits for kIdleSeconds of nothing.
    private var lastInteraction = Date()
    private var idleHeldBackLogged = false
    private var visibleModes: [Mode] {
        Mode.allCases.filter { (kGame || $0 != .game) && (kQuiz || $0 != .quiz) && (kExplore || $0 != .explore) }
    }
    private var quizBar: QuizBar?
    private var greetField: NSTextField?
    /// The 🌍 bar (GlobeBar.swift): the layout it was last built with, the room last measured beside the mode slide,
    /// the views its check reads (the greeting, the monitor and the sky, and the mode slide and the close box the room
    /// is measured between: each with the bar it was made for and the width it asked for), and its pending check.
    private var globeLayout = GlobeLayout.classic
    private var lastRoom: Int?
    private struct GlobeMade { weak var view: NSView?; weak var bar: NSTouchBar?; let asked: CGFloat }
    private var globeMade: [NSTouchBarItem.Identifier: GlobeMade] = [:]
    private var globeCheckGen = 0
    /// The bar a compact failure was rebuilt into: never rebuilt again (one rebuild per opening, whatever happens).
    private weak var globeRebuiltBar: NSTouchBar?

    /// When she last left: system sleep, screen sleep or the lock screen, whichever came first.
    /// Cleared once a greeting has taken it into account.
    private var away: Date?
    private var forceDefib = kForceDefib
    private var tick: Timer?
    private var greetTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ note: Notification) {
        guard TouchBarBridge.isAvailable else {
            print("No Touch Bar on this Mac."); NSApp.terminate(nil); return
        }
        print("placement \(kPlacement)  greet \(kGreetSeconds)s  tz \(TimeZone.current.identifier)")
        ECGGreetingView.timeScale = kGreetSlow

        TouchBarBridge.showsCloseBox(true)
        buildTray()

        if kFast { pomo.workLength = 25; pomo.restLength = 10 }
        Wardrobe.enabled = kWardrobe
        Wardrobe.load()

        pomo.onPhaseEnd = { [weak self] phase in
            // trackpad haptics: the Touch Bar has no haptic engine, but this does.
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            // a finished session earns confetti; a finished break, a happy hop
            if phase == .work {
                self?.pomoView?.mascot.celebrate(); self?.doctorPill?.director.trigger(.cheer)
                if kFamily { self?.sessionFinishedToday() }
            } else { self?.pomoView?.mascot.stretch() }
            self?.refresh()
        }

        deadlines.onChange = { [weak self] in
            self?.horizonView?.focusIndex = 0
            self?.horizonView?.needsDisplay = true
        }

        Log.trimIfLarge()
        Log.write("launch v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")  placement \(kPlacement)")
        Log.write("shelved features: fortune \(kFortune ? "ON" : "off")")
        installSignalHandlers()
        observeWakeAndUnlock()
        if kNotes {
            if let n = kFakeNote {
                // testing: no fetching (it would overwrite the fake), and after the launch greeting so the envelope shows
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.notes.simulate(n) }
            } else {
                notes.start()                              // the cached note works at once; the fetch lands in the background
            }
            notes.onNew = { [weak self] _ in self?.noteArrived() }
        }
        if kHeadphones || kBop || kMoments {
            audio.onHeadphones = { [weak self] on, _ in self?.headphonesChanged(on) }
            audio.onSound = { [weak self] _ in self?.updateDoctor() }      // she starts or stops bopping at once
            audio.start()                                  // event-driven CoreAudio listeners: nothing runs while nothing changes
            if kBop && kFakeSound { audio.simulateSound(true) }
            if kFakeHeadphones {
                var on = false
                let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in on.toggle(); self?.audio.simulateHeadphones(on) }
                RunLoop.main.add(t, forMode: .common)
                fakeHeadphonesTimer = t
            }
        }
        if kAmbulance { GameKind.enabled.insert(.ambulance) }
        if kExplore { GameKind.enabled.formUnion(GameKind.explore) }
        if kFamily { GameKind.enabled.formUnion([.coffee, .manakish, .familyPhoto, .familyLunch, .mountainTrip]) }
        if kFamily && !kProbeTouches { startWatchers() }   // the idle screen hears touches on any app's bar
        if kMoments && !kProbeTouches { startMoments() }
        if kProbeTouches {
            barTouches.start(probe: true)
            var reports = 0
            let t = Timer(timeInterval: 15, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                reports += 1
                Log.write("bar touches: \(self.barTouches.summary)")
                if reports >= 12 { timer.invalidate(); Log.write("bar touches: probe over") }
            }
            RunLoop.main.add(t, forMode: .common)
            probeTimer = t
            if kMoments { startMoments() }
        }
        if kTransition { ModeTransitionView.duration *= kTransitionSlow }
        if kDisco && kDiscoNow {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.startDisco() }
        }
        if kTransition && kTransitionDemo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.transitionDemo() }
        }
        if kGamesDemo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.gamesDemo() }
        }
        if kOpenGlobe {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.openGlobeForTest() }
        }
        if kKeys {
            keys.onKey = { [weak self] e in self?.keyPressed(e) }
            keys.onRhythm = { [weak self] r in self?.typingRhythm(r) }
            keys.start()                                   // asks for Input Monitoring once, then waits for it
            if let w = kFakeTyping {
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.keys.simulateTyping(wpm: w, seconds: 30) }
            }
        }
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, UpdateRules.components(v) != nil {
            let u = Updater(running: v)
            updater = u
            if Updater.isLoginAgent() {
                u.onRestart = { [weak self] in self?.teardown(); exit(0) }      // like SIGTERM: the Control Strip slot first
                // state.json is read off the main thread: the greeting waits for it (milliseconds), because a launch
                // right after a background update restarts her bar without one. updatesPaused is read at every check
                // and tick (not here), so setting it back to NO resumes without a restart.
                u.start(checks: kUpdate) { [weak self] justInstalled in
                    if !justInstalled { self?.greet() }
                }
            } else {
                // a test run never checks or installs; if it is the version just installed it proves it healthy too
                u.startHealthOnly()
                greet()
            }
        } else {
            greet()
        }

        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.onTick()
        }
    }

    /// Release the Control Strip slot before exiting.
    ///
    /// CRITICAL: if this process dies while it still has an item injected via
    /// addSystemTrayItem, ControlStrip can wedge -- brightness, volume, Siri
    /// and everything else vanish from the right of the bar until ControlStrip
    /// is restarted. pkill during an update is exactly that case.
    func teardown() {
        if let bar = fullBar, isPresented {
            TouchBarBridge.minimizeFullBar(bar)
        }
        TouchBarBridge.setControlStripPresence(kTrayItem, visible: false)
    }

    func applicationWillTerminate(_ note: Notification) { teardown() }

    // MARK: - Control Strip pill

    private func buildTray() {
        trayItem = NSCustomTouchBarItem(identifier: kTrayItem)
        if kDoctorReel || kDoctorLive {
            let pill = DoctorPill()
            pill.target = self
            pill.action = #selector(trayTapped)
            pill.translatesAutoresizingMaskIntoConstraints = false
            pill.widthAnchor.constraint(equalToConstant: DoctorPill.preferredSize.width).isActive = true
            pill.heightAnchor.constraint(equalToConstant: DoctorPill.preferredSize.height).isActive = true
            trayButton = pill
            doctorPill = pill
            trayItem.view = pill
            pill.director.onSegment = { Log.write("doctor: \($0)") }
            pill.director.paused = false
            if kDoctorLive { pill.director.startLive() } else { pill.director.play(DoctorDirector.reel) }
        } else {
            trayButton = NSButton(title: pillGlyph(), target: self, action: #selector(trayTapped))
            trayButton.bezelColor = Palette.accent
            trayButton.font = .systemFont(ofSize: 16, weight: .medium)
            trayButton.translatesAutoresizingMaskIntoConstraints = false
            trayWidth = trayButton.widthAnchor.constraint(equalToConstant: 42)
            trayWidth.isActive = true
            trayItem.view = trayButton
        }
        TouchBarBridge.addToControlStrip(trayItem)
    }

    /// Tell the doctor what is going on, once a second (the battery only every 30 s: it changes slowly).
    private func updateDoctor() {
        guard let pill = doctorPill, kDoctorLive else { return }
        if doctorTicks % 30 == 0 {
            var p = PowerMonitor.read()
            if let f = kFakeBattery { p = PowerState(percent: f, onAC: false, charging: false, minutesRemaining: nil) }
            doctorLowBattery = !p.onAC && p.percent <= 15
        }
        doctorTicks += 1
        var s = DoctorDirector.Situation()
        s.focusing = pomo.isRunning && pomo.phase == .work
        s.onBreak = pomo.isRunning && pomo.phase == .rest
        s.lowBattery = doctorLowBattery
        s.day = DayPart.at(hour: kFakeHour ?? Calendar.current.component(.hour, from: Date()))
        s.noteWaiting = kNotes && notes.pending != nil && notes.shownCount == 0   // an envelope until a greeting shows it
        s.typing = kKeys && Date().timeIntervalSince(lastKeyAt) < 4              // she is typing: the doctor types too
        s.headphones = kHeadphones && headphonesOn                                // black over-ears, like hers
        s.soundPlaying = kBop && audio.soundPlaying                               // she bops along
        if s != pill.director.situation { pill.director.situation = s }
    }

    /// Emoji only — the Control Strip hard-clamps injected items to ~one glyph.
    private func pillGlyph() -> String {
        if pomo.isRunning { return pomo.phase == .rest ? "🟠" : "🍅" }
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12:  return "☀️"
        case 12..<18: return "👋"
        case 18..<23: return "🌙"
        default:      return "✨"
        }
    }

    /// The moon ALWAYS opens the bar; closing is the ✕'s job.
    ///
    /// It used to toggle on isPresented, but that flag goes stale whenever
    /// the SYSTEM closes the bar behind our back -- the esc-position close
    /// box, Now Playing taking over, an app grabbing the strip. The next tap
    /// then "closed" an already-closed bar and looked dead. Never toggle on
    /// state you can't observe.
    ///
    /// Also: no longer resets to STUDY -- it reopens on whatever mode she
    /// was last in.
    @objc private func trayTapped() {
        // the show has the whole bar, so the pill is hidden while it plays; a tap here means the system put it away
        if showingDisco { Log.write("disco: ended by a tap"); discoView?.stop(); showingDisco = false }
        // a game has the whole bar too, so a tap on the pill means the system put the game away: back to the menu
        if fullGame != nil { leaveFullGame(reopen: false, why: "the system put it away") }
        if showingMoment != nil { endMoment(why: "the system put it away", restore: false) }
        // the doctor is holding up Ahmad's envelope: a tap opens it (the greeting, with his note)
        if kNotes, kGreetSeconds > 0, !showingGreeting, doctorPill?.director.situation.noteWaiting == true {
            Log.write("note: opened from the doctor's envelope")
            touch()                                        // a tap is a touch, like every other path into the bar
            showNote(thenOpen: true)                       // she reached for her bar: it opens after the note
            return
        }
        greetTimer?.invalidate()
        if showingGreeting { ecgView?.stop(); showingGreeting = false }
        showingIdle = false
        touch()
        openBar()
    }

    // NOTE: there is deliberately no "step aside for browser media" logic.
    // It was tried (v1.4, v1.5) to cure Safari's collapsing Touch Bar tab strip.
    // An A/B with LoulouBar fully stopped then showed the glitch happens
    // WITHOUT us: when the ACTIVE tab is the one playing media, Safari collapses
    // its tab strip to a single thumbnail that cannot be tapped; on any other
    // tab it works. The moon only ever cost her the slot while a video played.

    // MARK: - Taking the moon back from Now Playing

    /// Apple's Now Playing item shares the moon's single Control Strip slot and
    /// takes it whenever media plays and the frontmost app is not showing its
    /// own media controls. In Notes, with a video playing in the background, the
    /// moon was simply gone and she could not open the bar.
    ///
    /// So: claim it back ONCE when another app comes to the front. Deliberately:
    ///  - one-shot per activation, never on a timer (v1.2's 5s timer made the
    ///    moon slide away and back, and fought Apple's item)
    ///  - never while Safari is in front: its Touch Bar is the delicate one, and
    ///    the moon is only displaced there when a non-media tab is active
    ///  - never during the greeting, whose bar is anchored on the moon
    /// Not gated on isPresented: that flag goes stale when the system's own X
    /// closes the bar, and asserting an item that is already present is harmless.
    private let safariIDs: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]

    private func appActivated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let id = app.bundleIdentifier,
              id != Bundle.main.bundleIdentifier,
              !safariIDs.contains(id),
              !showingGreeting
        else { return }
        TouchBarBridge.setControlStripPresence(kTrayItem, visible: true)
        Log.write("moon re-asserted for \(id)")
    }

    // MARK: - Greeting on wake

    /// pkill and launchctl unload send SIGTERM. Default disposition kills us
    /// instantly with no cleanup, leaving an orphaned Control Strip item.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                self?.teardown()
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
    }

    private func observeWakeAndUnlock() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in self?.appActivated(note) }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.greet() }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in self?.greet() }

        // The doctor stands still (no ticks at all) while the display is asleep.
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.doctorPill?.director.paused = asleep
                self?.displayAsleep = asleep
                self?.syncMascot()
            }
        }

        // Remember when she left, so a long absence can be told from a quick one.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.markAway()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in self?.markAway() }
        // The display can still be dark when didWake arrives. If a long absence is still unspent when the
        // screen really comes on, greet then (a short one is simply forgotten).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, let a = self.away else { return }
            if Date().timeIntervalSince(a) >= kAwayThreshold { self.greet() } else { self.away = nil }
        }
    }

    private func markAway() { if away == nil { away = Date() } }

    /// Welcome or defibrillator? Decided once per absence, and only while the display is on: a dark wake in
    /// the middle of the night must not spend it.
    private func takeGreetingStyle() -> ECGGreetingView.Style {
        if forceDefib { forceDefib = false; return .defib }
        if kAlwaysDefib { away = nil; return .defib }
        guard let a = away, CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return .welcome }
        away = nil
        let secs = Date().timeIntervalSince(a)
        guard secs >= kAwayThreshold else { return .welcome }
        Log.write(String(format: "away %.1f h: defibrillator", secs / 3600))
        return .defib
    }

    /// Trackpad haptics (the Touch Bar has none): lub is the firm tap, dub the lighter one, the shock a double thump.
    private func pulseHaptic(_ p: ECGGreetingView.Pulse) {
        let h = NSHapticFeedbackManager.defaultPerformer
        switch p {
        case .lub:   h.perform(.generic, performanceTime: .now)
        case .dub:   h.perform(.alignment, performanceTime: .now)
        case .shock:
            Log.write("defib: shock")
            h.perform(.levelChange, performanceTime: .now)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { h.perform(.generic, performanceTime: .now) }
        }
    }

    private func greet() {
        guard kGreetSeconds > 0 else { return }
        let style = takeGreetingStyle()
        Log.write(style == .defib ? "greeting (defibrillator)" : "greeting")
        doctorPill?.director.trigger(.wave)                         // she waves hello while the greeting plays
        if showingDisco { discoView?.stop(); showingDisco = false } // a wake mid-show: the greeting wins
        if fullGame != nil { leaveFullGame(reopen: false, why: "a greeting") }   // and mid-game
        if showingMoment != nil { endMoment(why: "a greeting", restore: false) } // and mid-moment
        lastGreetAt = Date()
        greetMessages = []
        greetHasNote = false
        if kNotes, let note = notes.pending {
            greetMessages.append("💌  Ahmad: \(note)")
            greetHasNote = true                                     // counted as read when its line comes on screen
            momentQueue.removeAll { if case .plane = $0.request { return true }; return false }   // no plane for it now
        }
        showingIdle = false
        showingGreeting = true
        greetStyle = style
        openBar()
        greetTimer?.invalidate()
        // Hold until the sweep finishes, plus 2s to read it, plus every message -- independent of
        // --greet-seconds, so the two can never drift apart. With no messages this is duration + 2 s, as before.
        let hold = max(kGreetSeconds, ECGGreetingView.holdTime(style, text: greetingText(), messages: greetMessages))
        reopenAfterGreeting = false
        greetTimer = Timer.scheduledTimer(withTimeInterval: hold, repeats: false) { [weak self] _ in
            self?.endGreeting(reopen: false)
        }
    }

    /// The greeting (or a heads-up) is over: put the bar away -- or give her mode back -- and play a note that
    /// arrived meanwhile. If the system's own X already closed the bar, only the flags are cleared: closing a
    /// closed bar replays the anchor animation (the pill slides away for nothing).
    private func endGreeting(reopen: Bool) {
        ecgView?.stop()
        showingGreeting = false
        if kMoments { DispatchQueue.main.async { [weak self] in self?.specialDayAfterGreeting() } }
        if fullBar?.isVisible == true {
            // her bar comes back: the idle helix waits from now, not from her last touch before the note
            // (otherwise it took over within a second of the note ending)
            if reopen { touch(); openBar() } else { closeBar() }
        } else {
            isPresented = false
            syncMascot()
        }
        if noteAfterGreeting {
            noteAfterGreeting = false
            showNote(thenOpen: false)
        }
    }

    /// A new note from Ahmad was fetched. Right after a greeting that went without it (the wake fetch lost the race),
    /// it plays at once; during one, as soon as it ends; otherwise the doctor's envelope and the next greeting carry it.
    private func noteArrived() {
        if kMoments, momentAvailable(.plane(test: nil)), kNotes, let note = notes.pending, notes.shownCount == 0 {
            Log.write("moments: a new note: the plane")
            _ = note
            requestMoment(.plane(test: nil))
            return
        }
        guard kNotes, kGreetSeconds > 0 else { return }
        if showingGreeting { if !greetHasNote { noteAfterGreeting = true } }
        else if Date().timeIntervalSince(lastGreetAt) < 120 { showNote(thenOpen: false) }
    }

    /// Ahmad's note on its own: one quick heartbeat sweep and the line (a long one slides), then her bar back as it
    /// was -- or opened, when she tapped the doctor's envelope to get here. Never over a Mug Run or a dark screen.
    private func showNote(thenOpen: Bool) {
        guard kNotes, let note = notes.pending, !showingGreeting, !showingDisco, fullGame == nil, showingMoment == nil,
              gameView?.engine.phase != .running,
              CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        Log.write("note: shown on its own")
        momentQueue.removeAll { if case .plane(nil) = $0.request { return true }; return false }
        let reopen = thenOpen || (isPresented && fullBar?.isVisible == true && !showingIdle)
        greetTimer?.invalidate()
        showingIdle = false
        showingGreeting = true
        greetStyle = .headsUp
        headsUpLine = "💌  Ahmad: \(note)"
        greetMessages = []
        greetHasNote = true
        openBar()
        reopenAfterGreeting = reopen
        greetTimer = Timer.scheduledTimer(withTimeInterval: ECGGreetingView.holdTime(.headsUp, text: headsUpLine),
                                          repeats: false) { [weak self] _ in self?.endGreeting(reopen: reopen) }
    }

    // MARK: - Full bar

    private func items(for m: Mode) -> [NSTouchBarItem.Identifier] {
        switch m {
        case .study:
            if kExplore && pomo.isRunning && pomo.phase == .rest {     // a break: the breathing coach is one tap away
                return [kModeItem, .fixedSpaceSmall, kPomoBar, .fixedSpaceSmall, kBreatheItem, .flexibleSpace, kCloseItem]
            }
            return [kModeItem, .fixedSpaceSmall, kPomoBar, .flexibleSpace, kCloseItem]
        case .horizon:
            return [kModeItem, .fixedSpaceSmall, kHorizonItem, .flexibleSpace, kCloseItem]
        case .clinical:
            return [kModeItem, .fixedSpaceSmall, kWeightItem, .fixedSpaceSmall, kDoseItem, .flexibleSpace, kCloseItem]
        case .labs:
            return [kModeItem, .fixedSpaceSmall, kLabsItem, .fixedSpaceSmall, kLabRange, .flexibleSpace, kCloseItem]
        case .life:
            // compact first (no small spaces between the three, a narrower monitor and sky), unless it has already
            // failed for this greeting in this room; the classic bar is exactly the one it always was (GlobeBar.swift)
            globeLayout = globeDecision()
            if globeLayout == .compact {
                return [kModeItem, .fixedSpaceSmall, kGreetItem, kPowerItem, kSkyItem, .flexibleSpace, kCloseItem]
            }
            return [kModeItem, .fixedSpaceSmall, kGreetItem, .fixedSpaceSmall,
                    kPowerItem, .fixedSpaceSmall, kSkyItem, .flexibleSpace, kCloseItem]
        case .game:
            guard kGames else { return [kModeItem, .fixedSpaceSmall, kGameItem, .flexibleSpace, kCloseItem] }
            return playingMugRun ? [kModeItem, .fixedSpaceSmall, kGameBackItem, kGameItem, .flexibleSpace, kCloseItem]
                                 : [kModeItem, .fixedSpaceSmall, kGameMenuItem, .flexibleSpace, kCloseItem]
        case .explore:
            return [kModeItem, .fixedSpaceSmall, kExploreMenuItem, .flexibleSpace, kCloseItem]
        case .quiz:
            return [kModeItem, .fixedSpaceSmall, kQuizItem, .flexibleSpace, kCloseItem]
        }
    }

    private func openBar() {
        // Only replace a bar we think is up (e.g. the greeting firing over an
        // open bar). Minimising an already-closed bar replayed the anchor
        // animation and made the moon slide away on every tap.
        if kTransition { transitionView.cancel() }     // nothing may land on top of a greeting, the helix or a new bar
        if isPresented, let old = fullBar { TouchBarBridge.minimizeFullBar(old) }
        let bar = NSTouchBar()
        bar.delegate = self
        let moment = showingDisco || showingGreeting || showingIdle ? nil : showingMoment   // a moment, if that is what opens
        let game = showingDisco || showingGreeting || showingIdle || moment != nil ? nil : fullGame   // a full-bar game
        let idleFull = showingIdle && currentIdleKind != .helix
        bar.defaultItemIdentifiers = showingDisco ? [kDiscoItem]
            : showingGreeting ? [.flexibleSpace, kECGItem, .flexibleSpace]
            : idleFull ? [kIdleFullItem]
            : showingIdle ? [.flexibleSpace, kHelixItem, .flexibleSpace]
            : moment != nil ? [kMomentItem]
            : game != nil ? [kFullGameItem]
            : items(for: mode)
        fullBar = bar
        idleHeldBackLogged = false
        if showingIdle { idleOpenedAt = Date() }
        isPresented = TouchBarBridge.presentFullBar(bar, from: kTrayItem, placement: showingDisco || game != nil || moment != nil || idleFull ? 1 : kPlacement)
        let opened = "bar opened (\(showingDisco ? "disco, the whole bar" : (showingGreeting ? "greeting" : (showingIdle ? "idle: \(currentIdleKind.rawValue)" : (moment.map { "moment: \($0.key), the whole bar" } ?? game.map { "game: \($0.key), the whole bar" } ?? "\(mode)")))))"
        Log.write(opened); shown(opened)
        if kTransition, !showingGreeting, !showingIdle, game == nil, moment == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.measureRoom() }
        }
        if globeBarShowing { scheduleGlobeCheck() }       // the 🌍 bar: did all three make it on? (GlobeBar.swift)
        syncMascot()
        // NOTE: do NOT hide the tray item here. It is the anchor passed to
        // presentSystemModalTouchBar -- hiding it tears down the whole
        // presentation. The pill staying visible is the cost of placement 0.
        refresh()
    }

    /// The mascot only animates while its own bar is actually on screen: the
    /// pomodoro bar, open, and not the greeting. Otherwise it is paused and
    /// costs nothing.
    private func syncMascot() {
        // a mode's bar is what she is looking at (not while the transition covers it: the completion resumes it)
        let live = isPresented && !showingGreeting && !showingIdle && !showingDisco && fullGame == nil && showingMoment == nil
            && !(kTransition && transitionView.isPlaying)
        pomoView?.mascot.paused = !(live && mode == .study)
        // the battery monitor sweeps only while the globe bar is what she is looking at
        powerView?.paused = !(live && mode == .life && !displayAsleep)
        // the game's clock runs only while its bar is what she is looking at (leaving abandons a run)
        gameView?.paused = !(live && mode == .game && (!kGames || playingMugRun))
        // a full-bar game ticks only while it has the bar
        fullGameView?.paused = !(isPresented && fullGame != nil && !showingGreeting && !showingIdle && !showingDisco && showingMoment == nil
                                 && !displayAsleep)
        // whichever idle screen is up turns only while it is actually what she is looking at
        let idleLive = isPresented && showingIdle && !displayAsleep          // a dark Touch Bar draws nothing
        helixView?.paused = !(idleLive && currentIdleKind == .helix)
        houseIdleView?.paused = !(idleLive && currentIdleKind == .house)
        hospitalIdleView?.paused = !(idleLive && currentIdleKind == .hospital)
    }

    // MARK: - The easter egg (--disco)

    private func startDisco() {
        greetTimer?.invalidate()
        if showingGreeting { ecgView?.stop(); showingGreeting = false }
        showingIdle = false
        showingDisco = true
        openBar()                                          // the whole bar: placement 1
    }

    /// The show is over: her mode's bar comes back with the Control Strip -- unless the system's X already put the
    /// bar away (never pop a bar back up that she closed).
    private func endDisco() {
        guard showingDisco else { return }
        showingDisco = false
        touch()
        Log.write("disco: done, \(discoView?.framesDrawn ?? 0) frames drawn at \(Int(discoView?.bounds.width ?? 0)) pt")
        guard fullBar?.isVisible == true else { Log.write("disco: over, bar already put away"); isPresented = false; syncMascot(); return }
        Log.write("disco: over, back to \(mode)")
        openBar()
    }

    /// The show starts at a width known to fit (572 pt, the greeting's, or what fitted last time) and is then widened to
    /// the whole bar. An item too wide for the bar is silently left out (v1.28's transition drew 0 frames), so if it
    /// stops drawing after the change it goes straight back to the width that worked, and says so in the log.
    private func fitDisco(_ d: DiscoView) {
        guard showingDisco, discoView === d, let c = discoWidth, let win = d.window else {
            Log.write("disco: not on the bar yet (\(d.framesDrawn) frames)"); return
        }
        let room = (win.contentView?.bounds.width ?? win.frame.width).rounded(.down)
        let want = max(c.constant, room - 16)
        Log.write("disco: on the bar at \(Int(c.constant)) pt (\(d.framesDrawn) frames); the bar is \(Int(room)) pt wide")
        guard want > c.constant + 4 else { return }
        let before = d.framesDrawn, was = c.constant
        c.constant = want
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.showingDisco, self.discoView === d else { return }
            if d.framesDrawn - before < 4 {
                c.constant = was
                Log.write("disco: \(Int(want)) pt is too wide (\(d.framesDrawn - before) frames), back to \(Int(was))")
            } else {
                UserDefaults.standard.set(Double(want), forKey: "discoWidth")
                Log.write("disco: widened to \(Int(want)) pt (\(d.framesDrawn - before) frames since)")
            }
        }
    }

    // MARK: - Moments (--moments)

    private func startMoments() {
        currentNoteForPlane = { [weak self] in
            guard let self, kNotes, let n = self.notes.pending, self.notes.shownCount == 0 else { return nil }
            return n
        }
        startWatchers()
        power.onChange = { [weak self] old, new in self?.powerChanged(old, new) }
        power.start()
        screenshots.onShot = { [weak self] in self?.snapImage = nil; self?.requestMoment(.snap) }
        screenshots.onImage = { [weak self] img in self?.snapArrived(img) }
        secretWords = SecretWordMatcher(words: secretWordTriggers())
        if let k = kMomentNow { DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.momentNow(k) } }
        Log.write("moments: on (\(secretWords.words.count) secret words)")
    }

    /// What the moments and the idle screen need to know before taking the bar: touches on the Touch Bar (any app's),
    /// the camera (a call), the lock screen. Once.
    private func startWatchers() {
        guard !watchersStarted else { return }
        watchersStarted = true
        barTouches.start()
        callCamera.start()
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.screenLocked = true }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.screenLocked = false }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.barTouches.restartAfterWake() }
        }
    }

    /// --moment-now: one moment on demand, to see it on the real bar (the plane carries a test line, never a real note).
    private func momentNow(_ key: String) {
        let year = Calendar.current.component(.year, from: Date())
        let r: MomentRequest?
        switch key {
        case "plane": r = .plane(test: "a test note ✈️ (not a real one)")
        case "snap": r = .snap
        case "surge": r = .surge
        case "fullcharge": r = .fullCharge
        case "codeblue": r = .codeBlue(percent: 5)
        case "independence": r = .independence
        case "birthday": r = .birthday
        case "newyear": r = .newYear(year: year + 1, countdown: false)
        case "newyear-countdown": r = .newYear(year: year + 1, countdown: true)
        default: r = key.hasPrefix("word-") ? .word(String(key.dropFirst(5))) : nil
        }
        guard let r else { Log.write("moments: no moment called \(key)"); return }
        Log.write("moments: \(r.key) on demand (test)")
        momentLastPlayed[r.key] = nil
        requestMoment(r)
    }

    /// Something happened that deserves a moment: it plays as soon as the bar is free, or is dropped once it has
    /// waited too long (MomentRequest.patience).
    private func requestMoment(_ r: MomentRequest) {
        guard kMoments else { return }
        guard momentAvailable(r) else { Log.write("moments: \(r.key) is not in this build"); return }
        if let last = momentLastPlayed[r.key], Date().timeIntervalSince(last) < r.cooldown {
            Log.write("moments: \(r.key) skipped (played \(Int(Date().timeIntervalSince(last))) s ago)")
            if case .snap = r { snapImage = nil }
            return
        }
        if showingMoment?.key == r.key || momentQueue.contains(where: { $0.request.key == r.key }) { return }
        momentQueue.append((r, Date()))
        tryMoments()
    }

    /// Plays the next moment if nobody is using the bar. On every tick, and whenever something changes.
    private func tryMoments() {
        guard kMoments else { return }
        let now = Date()
        momentQueue.removeAll { item in
            let late = now.timeIntervalSince(item.since) > item.request.patience
            if late {
                Log.write("moments: \(item.request.key) dropped (waited too long)")
                if case .snap = item.request { snapImage = nil }
            }
            return late
        }
        guard showingMoment == nil, !momentQueue.isEmpty else { return }
        // her own actions first, then the order they came in; a waiting one never holds back one that may play
        let order = momentQueue.indices.sorted {
            (momentQueue[$0].request.isHerAction ? 0 : 1, $0) < (momentQueue[$1].request.isHerAction ? 0 : 1, $1)
        }
        guard let i = order.first(where: { momentBlocker(for: momentQueue[$0].request) == nil }) else {
            let head = momentQueue[order[0]]
            if let why = momentBlocker(for: head.request) {
                let tag = head.request.key + why
                if momentWaitLogged != tag { momentWaitLogged = tag; Log.write("moments: \(head.request.key) waits (\(why))") }
            }
            return
        }
        momentWaitLogged = nil
        let next = momentQueue.remove(at: i)
        playMoment(next.request)
    }

    /// Why a moment must not take the bar right now (nil: it may). Her bar is hers first.
    private func momentBlocker(for r: MomentRequest) -> String? {
        if showingGreeting { return "the greeting" }
        if showingDisco { return "the disco" }
        if fullGame != nil { return "a game on the whole bar" }
        if gameView?.engine.phase == .running { return "a Mug Run" }
        if kTransition && transitionView.isPlaying { return "a mode switch" }
        if !Self.builtInDisplayOn() { return "the lid is closed or the screen is asleep" }
        // asked each time: a launch on the lock screen gets no lock notification
        if screenLocked || Self.screenIsLocked() { return "the screen is locked" }
        if barTouches.secondsSinceTouch() < 4 { return "the bar is being touched" }
        // her bar, or the helix she just woke, in use
        if isPresented && fullBar?.isVisible == true && Date().timeIntervalSince(lastInteraction) < 10 {
            return "she is using her bar"
        }
        if callCamera.cameraOn { return "a camera is on" }
        guard !r.isHerAction else { return nil }       // a screenshot, a word, the charger: it answers her now
        if case .codeBlue = r, let idle = BarTouchWatch.hidIdle(), idle > 120 { return "nobody is at the Mac" }
        guard !r.isUrgent else { return nil }          // the battery's cable, the New Year countdown
        if audio.soundPlaying { return "something is playing" }   // music, a video, a call
        if Date().timeIntervalSince(lastKeyAt) < 3 { return "she is typing" }
        if let idle = BarTouchWatch.hidIdle(), idle > 120 { return "nobody is at the Mac" }
        return nil
    }

    /// The Mac's own screen, on and awake (closed lid with an external screen: off, and so is the Touch Bar).
    static func builtInDisplayOn() -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var n: UInt32 = 0
        guard CGGetOnlineDisplayList(8, &ids, &n) == .success else { return CGDisplayIsAsleep(CGMainDisplayID()) == 0 }
        for id in ids.prefix(Int(n)) where CGDisplayIsBuiltin(id) != 0 {
            return CGDisplayIsAsleep(id) == 0 && (CGDisplayIsActive(id) != 0 || CGDisplayIsInMirrorSet(id) != 0)
        }
        return false
    }

    static func screenIsLocked() -> Bool {
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (d["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    private func playMoment(_ r: MomentRequest) {
        momentReturn = (isPresented && fullBar?.isVisible == true) ? (showingIdle ? .idle : .bar) : .closed
        showingIdle = false
        showingMoment = r
        momentStartedAt = Date()
        planeSeenUntil = Date()
        momentLastPlayed[r.key] = Date()
        if let day = r.specialDay { UserDefaults.standard.set(Self.dayStamp(), forKey: "moments.celebrated.\(day.rawValue)") }
        Log.write("moments: \(r.key) plays (the bar was \(momentReturn.rawValue))")
        shown("moments: \(r.key) plays")
        openBar()
    }

    /// The moment is over: her bar comes back exactly as it was (her mode's bar, the helix, or closed). `restore`
    /// is false when something else takes the bar now (a greeting) or the system already put it away.
    private func endMoment(why: String, restore: Bool = true) {
        guard let r = showingMoment else { return }
        showingMoment = nil
        let v = momentView
        momentView = nil
        momentWidth = nil
        v?.stop()
        Log.write("moments: \(r.key) over (\(why); \(v?.framesDrawn ?? 0) frames at \(Int(v?.bounds.width ?? 0)) pt)")
        shown("moments: \(r.key) over (\(why))")
        // her note counts as read only if the real plane got to unroll it (the letter lands at 3.8 s) and drew it
        if case .plane(nil) = r, kNotes {
            // on screen until now for a tap or its end, until the last tick that saw it for anything else (the system's X)
            let seen = (why == "a tap" || why == "done" ? Date() : min(Date(), planeSeenUntil)).timeIntervalSince(momentStartedAt)
            let flown = (v as? PlaneNoteScene)?.message
            if seen >= 5.5, (v?.framesDrawn ?? 0) > 30, flown != nil, flown == notes.pending { notes.markShown() }
            if kMoments, notes.pending != nil, notes.shownCount == 0, !momentQueue.contains(where: { $0.request.key == "plane" }) {
                momentQueue.append((.plane(test: nil), Date()))           // a newer note, or the same one unread: its own plane
            }
        }
        if case .snap = r { snapImage = nil }
        // the moment finished on its own (not a tap, not interrupted): she can keep playing with what it led into
        if why == "done", restore, fullBar?.isVisible == true {
            if case .familyLunch = r { Log.write("moments: familylunch flows into the table"); startGame(.familyLunch); return }
            if case .mountainTrip = r { Log.write("moments: mountaintrip flows into the drive"); startGame(.mountainTrip); return }
        }
        guard restore else { syncMascot(); return }
        guard fullBar?.isVisible == true else { isPresented = false; syncMascot(); return }
        switch momentReturn {
        case .bar: touch(); openBar()
        case .idle: showingIdle = true; openBar()
        case .closed: putBarAway()
        }
    }

    /// Back to the Control Strip, as if the bar had never opened (a moment that came while her bar was closed).
    private func putBarAway() {
        if let bar = fullBar { TouchBarBridge.minimizeFullBar(bar) }
        isPresented = false
        showingIdle = false
        syncMascot()
        TouchBarBridge.setControlStripPresence(kTrayItem, visible: true)
    }

    /// On the tick: a moment whose bar the system took away is let go, none outstays 40 s, and the queue moves on.
    private func checkMoment() {
        guard showingMoment != nil else { tryMoments(); return }
        if fullBar?.isVisible == true { planeSeenUntil = Date() }
        let age = Date().timeIntervalSince(momentStartedAt)
        if age > 2, fullBar?.isVisible != true {
            endMoment(why: "the bar was put away", restore: false)
            isPresented = false
            syncMascot()
        } else if age > 40 {
            endMoment(why: "too long")
        }
    }

    /// Like the games: start at the width the disco proved (or 572 pt), and check frames are drawn.
    private func fitMoment(_ v: MomentView, retry: Bool = true) {
        guard showingMoment != nil, momentView === v, let c = momentWidth else { return }
        guard v.framesDrawn > 0, v.window != nil else {
            if retry, c.constant > DiscoView.preferredWidth {
                Log.write("moments: not drawn at \(Int(c.constant)) pt, trying \(Int(DiscoView.preferredWidth))")
                c.constant = DiscoView.preferredWidth
                v.needsDisplay = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.fitMoment(v, retry: false) }
            } else {
                Log.write("moments: not on the bar (\(v.framesDrawn) frames at \(Int(c.constant)) pt)")
                endMoment(why: "not on the bar")
            }
            return
        }
        Log.write("moments: on the bar at \(Int(c.constant)) pt (\(v.framesDrawn) frames)")
    }

    private func powerChanged(_ old: PowerState?, _ new: PowerState) {
        if new.onAC {
            codeBlueArmed = true
            momentQueue.removeAll { if case .codeBlue = $0.request { return true }; return false }   // plugged in: no cable
        }
        for r in PowerWatch.moments(old: old, new: new, codeBlueArmed: codeBlueArmed) {
            Log.write("moments: power: \(r.key) at \(new.percent)%")
            requestMoment(r)
        }
    }

    private func snapArrived(_ img: CGImage) {
        let wanted = { if case .snap = self.showingMoment { return true }; return self.momentQueue.contains { $0.request.key == "snap" } }()
        guard wanted else { return }
        snapImage = img
        if case .snap = showingMoment { (momentView as? ShowsImage)?.show(image: img) }
        Log.write("snap: the picture arrived")
    }

    /// After a greeting: Lebanon's Independence Day, her birthday, New Year's Day (once each, that day).
    private func specialDayAfterGreeting() {
        // her birthday is 1 August (Ahmad); `defaults write ca.loulou.touchbar birthday -string MM-dd` overrides it
        guard let day = SpecialDay.on(Date(), birthday: UserDefaults.standard.string(forKey: "birthday") ?? "08-01") else { return }
        guard UserDefaults.standard.string(forKey: "moments.celebrated.\(day.rawValue)") != Self.dayStamp() else { return }
        switch day {
        case .independence: requestMoment(.independence)
        case .birthday: requestMoment(.birthday)
        case .newYear: requestMoment(.newYear(year: Calendar.current.component(.year, from: Date()), countdown: false))
        }
    }

    static func dayStamp(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Sunday, 13:00-14:30: the family gathers for lunch. `cooldown` (20 h) keeps it to once that Sunday.
    private func checkFamilyLunch() {
        let c = Calendar.current.dateComponents([.weekday, .hour, .minute], from: Date())
        guard c.weekday == 1, let h = c.hour else { return }                 // Sunday (1), lunchtime
        guard h == 13 || (h == 14 && (c.minute ?? 0) < 30) else { return }
        requestMoment(.familyLunch)
    }

    /// A pomodoro session just finished: on her 4th of the day, the family dances (the count resets with the day).
    private func sessionFinishedToday() {
        let d = UserDefaults.standard
        let stamp = Self.dayStamp()
        var count = d.string(forKey: "pomoSessions.day") == stamp ? d.integer(forKey: "pomoSessions.count") : 0
        count += 1
        d.set(stamp, forKey: "pomoSessions.day")
        d.set(count, forKey: "pomoSessions.count")
        if count == 4 { requestMoment(.familyDabke(sessions: count)) }
    }

    /// 22:30-23:30: her bedtime. `cooldown` (20 h) keeps it to once that night.
    private func checkGoodNight() {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        guard let h = c.hour, let m = c.minute else { return }
        guard (h == 22 && m >= 30) || h == 23 else { return }
        requestMoment(.goodNight)
    }

    /// Friday, 18:00-20:00: up to the mountains for the weekend.
    private func checkMountainTrip() {
        let c = Calendar.current.dateComponents([.weekday, .hour], from: Date())
        guard c.weekday == 6, let h = c.hour, h >= 18, h < 20 else { return }         // Friday (6), evening
        requestMoment(.mountainTrip)
    }

    // MARK: - The games (--games)

    /// She picked a game on the menu: Mug Run plays right there, the others take over the whole bar.
    private func startGame(_ k: GameKind, demo: Bool = false) {
        touch()
        guard isPresented, !showingGreeting, !showingIdle, !showingDisco, fullGame == nil, showingMoment == nil else { return }
        guard k.fullBar || mode == .game else { return }   // Mug Run plays in the 🎮 bar only
        if !demo {                                     // the self-test leaves her NEW badges and last game alone
            k.markOpened()
            if k.shelf == .games { GameKind.last = k }
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        if !k.fullBar {
            Log.write("games: mug run, in the game bar")
            shown("games: mug run, in the game bar")
            playingMugRun = true
            fullBar?.defaultItemIdentifiers = items(for: .game)
            syncMascot()
            return
        }
        Log.write("games: \(k.key), the whole bar")
        shown("games: \(k.key), the whole bar")
        fullGame = k
        fullGameSince = Date()
        openBar()
    }

    /// --games-demo: the 🎮 bar, then every game in turn for a few seconds and back to the menu, then the bar closes.
    private func gamesDemo(step: Int = 0) {
        let tour = GameKind.playable
        if step == 0 {
            if showingGreeting || showingDisco {           // the launch greeting (or a note) is still up: after it
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.gamesDemo() }
                return
            }
            Log.write("games demo: start")
            touch()
            demoReturnMode = mode
            mode = .game
            playingMugRun = false
            openBar()
        }
        guard step < tour.count else {
            Log.write("games demo: done")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.endGamesDemo(stopped: false) }
            return
        }
        let k = tour[step]
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            guard self.isPresented, self.mode == .game, !self.showingGreeting, !self.showingIdle,
                  self.fullGame == nil else { self.endGamesDemo(stopped: true); return }
            self.startGame(k, demo: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self else { return }
                if k.fullBar {
                    guard self.fullGame == k else { self.endGamesDemo(stopped: true); return }
                    self.leaveFullGame(reopen: true, why: "the demo")
                } else {
                    guard self.playingMugRun else { self.endGamesDemo(stopped: true); return }
                    self.backToGameMenu()
                }
                self.gamesDemo(step: step + 1)
            }
        }
    }

    /// The self-test is over: its bar closes (unless something else has the bar now) and her own mode comes back.
    private func endGamesDemo(stopped: Bool) {
        if stopped { Log.write("games demo: stopped") }
        else if isPresented, mode == .game, !showingGreeting, !showingIdle, !showingDisco, fullGame == nil { closeBar() }
        mode = demoReturnMode
    }

    /// The 🫁 beside the pomodoro during a break: the breathing coach on the whole bar.
    @objc private func breatheTapped() {
        Log.write("breathe: opened from the break")
        startGame(.breathe)
    }

    /// --explore: the pomodoro bar shows the 🫁 while a break is on (checked on the tick).
    private func checkBreak() {
        let now = pomo.isRunning && pomo.phase == .rest
        guard now != breakShown else { return }
        breakShown = now
        guard isPresented, mode == .study, !showingGreeting, !showingIdle, !showingDisco, fullGame == nil, showingMoment == nil,
              !(kTransition && transitionView.isPlaying) else { return }
        fullBar?.defaultItemIdentifiers = items(for: .study)
    }

    /// The ‹ beside Mug Run: back to the menu.
    private func backToGameMenu() {
        touch()
        guard kGames, mode == .game, playingMugRun else { return }
        playingMugRun = false
        Log.write("games: back to the menu from mug run")
        shown("games: back to the menu from mug run")
        gameMenu?.reload()
        fullBar?.defaultItemIdentifiers = items(for: .game)
        syncMascot()
    }

    /// A full-bar game is over: its ‹ (back to the menu), or something else took the bar (the system's X, a greeting).
    private func leaveFullGame(reopen: Bool, why: String) {
        guard let k = fullGame else { return }
        fullGame = nil
        fullGameView?.paused = true
        let v = fullGameView
        fullGameView = nil                                 // nothing may unpause it again (a Memory round would replay)
        fullGameWidth = nil
        Log.write("games: left \(k.key) (\(why); \(v?.framesDrawn ?? 0) frames at \(Int(v?.bounds.width ?? 0)) pt)")
        shown("games: left \(k.key) (\(why))")
        touch()
        gameMenu?.reload()                                 // the tile shows her new best
        if reopen { openBar() } else { syncMascot() }       // the menu, with the mode slide and the Control Strip
    }

    /// The system's X (where esc lives) closes a full-bar game behind our back: a game must not tick on, unseen.
    private func checkFullGame() {
        if fullGame == .piano, Date().timeIntervalSince(lastInteraction) > 180 {
            leaveFullGame(reopen: fullBar?.isVisible == true, why: "the piano sat idle for 3 minutes")   // its audio stops
            return
        }
        guard let k = fullGame, Date().timeIntervalSince(fullGameSince) > 3, fullBar?.isVisible != true else { return }
        Log.write("games: \(k.key) is not on screen any more")
        leaveFullGame(reopen: false, why: "the bar was put away")
        isPresented = false
        syncMascot()
    }

    /// A full-bar game starts at the width the disco proved on her bar (or 572 pt, which fits any bar), then is fitted
    /// to the bar the same way. A game sitting on its title screen draws nothing new by itself, so each step asks for
    /// a frame and checks one was drawn: an item too wide for the bar is silently left out and draws nothing.
    private func fitFullGame(_ v: BarGameView, _ k: GameKind, retry: Bool = true) {
        guard fullGame == k, fullGameView === v, let c = fullGameWidth else { return }
        guard v.framesDrawn > 0, let win = v.window else {
            if retry, c.constant > DiscoView.preferredWidth {
                Log.write("games: \(k.key) not drawn at \(Int(c.constant)) pt, trying \(Int(DiscoView.preferredWidth))")
                c.constant = DiscoView.preferredWidth
                v.needsDisplay = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.fitFullGame(v, k, retry: false) }
            } else {
                Log.write("games: \(k.key) is not on the bar (\(v.framesDrawn) frames at \(Int(c.constant)) pt)")
                leaveFullGame(reopen: true, why: "not on the bar")      // never a blank bar at placement 1
            }
            return
        }
        let room = (win.contentView?.bounds.width ?? win.frame.width).rounded(.down)
        let want = max(c.constant, room - 16)
        Log.write("games: \(k.key) on the bar at \(Int(c.constant)) pt (\(v.framesDrawn) frames); the bar is \(Int(room)) pt wide")
        guard want > c.constant + 4 else { return }
        let before = v.framesDrawn, was = c.constant
        c.constant = want
        v.needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.fullGame == k, self.fullGameView === v else { return }
            if v.framesDrawn == before {
                c.constant = was
                v.needsDisplay = true
                Log.write("games: \(Int(want)) pt is too wide (no frame drawn), back to \(Int(was))")
            } else {
                UserDefaults.standard.set(Double(want), forKey: "discoWidth")
                Log.write("games: widened to \(Int(want)) pt")
            }
        }
    }

    // MARK: - Her headphones (--headphones)

    /// Her headphones connected or disconnected: the mug hops into (or out of) black ones if its bar is up, every
    /// other mug and the doctor simply wear them from now on. Her saved outfit is not touched.
    private func headphonesChanged(_ on: Bool) {
        guard kHeadphones, on != headphonesOn else { return }
        headphonesOn = on
        Wardrobe.headphones = on
        pomoView?.mascot.headphonesConnected = on
        updateDoctor()
        Log.write("headphones: \(on ? "on" : "off")")
    }

    // MARK: - Her typing (--keys)

    private var focusing: Bool { pomo.isRunning && pomo.phase == .work }

    /// Every key (on the main run loop). Nothing about which key is kept or logged.
    private func keyPressed(_ e: KeyEvent) {
        if case .capsLock(let on) = e.kind {
            guard on != capsOn else { return }                 // react to changes only
            capsOn = on
            pomoView?.mascot.capsLock = on && focusing
            Log.write("keys: caps lock \(on ? "on" : "off")")
            return
        }
        if kMoments {
            if case .screenshot(let n, let clip) = e.kind {
                if momentAvailable(.snap) { screenshots.shortcut(n, toClipboard: clip) }
                return
            }
            // the word being typed lives only in the matcher, until it ends; nothing of it is logged
            if !e.isRepeat || e.kind == .backspace, let w = secretWords.key(e.kind), let show = secretWordShow(for: w) {
                requestMoment(.word(show))
            }
        }
        let typed = e.printable || e.kind == .backspace || e.kind == .enter
        if typed {
            lastKeyAt = Date()
            doctorPill?.director.keyPulse()                    // coalesced inside; nothing while she is paused
        }
        // the monitor's line: text keys only (arrows and shortcuts are not typing); free when its bar is not up
        let blip: PowerMonitorView.Keystroke?
        switch e.kind {
        case .letter, .other: blip = e.printable ? .letter : nil
        case .digit:          blip = e.printable ? .digit : nil
        case .space:          blip = e.printable ? .space : nil
        case .enter:          blip = .enter
        case .backspace:      blip = .backspace
        default:              blip = nil
        }
        if let b = blip { powerView?.keystroke(b) }
        // the mug: during a focus session (its calls do nothing unless the pomodoro bar is on screen)
        if focusing {
            if typed { pomoView?.mascot.keystroke() }
            if typed && keysOnFire { pomoView?.mascot.onFire() }   // her keys keep the flame alight
            if e.kind == .copy { pomoView?.mascot.wink() }
            if e.kind == .paste { pomoView?.mascot.pasteClone() }
        }
        if e.kind == .save { doctorPill?.director.trigger(.saved) }
    }

    /// The moments in her typing (one log line each, never the keys).
    private func typingRhythm(_ r: RhythmEvent) {
        switch r {
        case .onFire:
            keysOnFire = true
            if focusing { pomoView?.mascot.onFire() }
            Log.write("keys: on fire at \(Int(keys.wpm)) wpm")
        case .cooled:
            keysOnFire = false
            Log.write("keys: cooled")
        case .backspaceBurst:
            doctorPill?.director.trigger(.facepalm)
            if focusing { pomoView?.mascot.wince() }
            Log.write("keys: backspace burst")
        case .longMessageSent:
            doctorPill?.director.trigger(.sent)
            Log.write("keys: long message sent")
        case .typingStarted, .typingStopped, .pause:
            break
        }
    }

    /// A tap on the greeting ends it now: the hold timer, the view's clock and the flag, so nothing closes the bar
    /// twice (with messages the greeting can be up for ~20 s, long enough for a stale timer to matter).
    @objc private func greetingTapped() {
        greetTimer?.invalidate()
        noteAfterGreeting = false                           // dismissed: the doctor's envelope still carries a new note
        endGreeting(reopen: reopenAfterGreeting)
    }

    @objc private func closeBar() {
        guard let bar = fullBar else { return }
        if showingDisco { discoView?.stop(); showingDisco = false }
        if kTransition { transitionView.cancel() }
        playingMugRun = false
        TouchBarBridge.minimizeFullBar(bar)   // minimize, never dismiss — dismiss kills the pill
        isPresented = false
        showingIdle = false
        Log.write("bar closed by us")
        shown("bar closed by us")
        syncMascot()
        // Re-assert our Control Strip slot in case the system dropped it while
        // the bar was up. (Never on a timer: that fights Apple's own items.)
        TouchBarBridge.setControlStripPresence(kTrayItem, visible: true)
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        // map through the modes actually shown: a hidden mode in the middle would shift every raw index after it
        let i = sender.selectedSegment
        selectMode(i >= 0 && i < visibleModes.count ? visibleModes[i] : .study)
    }

    /// Go to a mode (from the segmented control or the sliding strip).
    private func selectMode(_ m: Mode) {
        touch()
        playingMugRun = false                          // the 🎮 bar opens on its menu again
        let from = mode
        mode = m
        if m != from { shown("mode: \(from) -> \(m)") }
        greetTimer?.invalidate()
        if kTransition {
            let now = Date()
            let quick = now.timeIntervalSince(lastModeSwitch) < 1.0
            lastModeSwitch = now
            transitionView.cancel()                    // one still playing gives way to this switch (its completion is dropped)
            if m != from, !quick, isPresented, !showingGreeting, !showingIdle {
                // the content area plays the impulse; the mode slide and the close box stay where they are
                fullBar?.defaultItemIdentifiers = [kModeItem, .fixedSpaceSmall, kTransitionItem, .flexibleSpace, kCloseItem]
                Log.write("transition: \(kTransitionStyle.rawValue) \(from) -> \(m)")
                transitionView.play { [weak self] in
                    guard let self, self.isPresented, !self.showingGreeting, !self.showingIdle else { return }
                    self.fullBar?.defaultItemIdentifiers = self.items(for: self.mode)
                    if self.mode == .life { self.scheduleGlobeCheck() }
                    self.syncMascot()
                    self.refresh()
                }
                syncMascot()
                refresh()
                return
            }
        }
        // 🌍 again on its own bar after the fit decision changed (another hour's greeting, another room): the Touch Bar
        // keeps the item of an identifier that stays, so the views would keep the other layout's widths. A fresh bar.
        if m == .life, from == .life, globeBarShowing, fullBar != nil, case let now = globeDecision(), now != globeLayout {
            Log.write("globe bar: 🌍 again, now \(now.rawValue) (was \(globeLayout.rawValue)): a fresh bar")
            openBar()
            return
        }
        fullBar?.defaultItemIdentifiers = items(for: mode)
        if globeBarShowing { scheduleGlobeCheck() }
        syncMascot()
        refresh()
    }

    /// How much room the bar really leaves between the mode slide and the close box: the transition is sized to it
    /// (an item too wide for the bar is silently left out).
    private func measureRoom() {
        guard kTransition, isPresented, !showingGreeting, !showingIdle, let close = closeButton,
              let strip = modeScrubber?.scrubber ?? fullBar?.item(forIdentifier: kModeItem)?.view,
              let w1 = strip.window, let w2 = close.window, w1 === w2 else { return }
        let stripMaxX = strip.convert(strip.bounds, to: nil).maxX, closeMinX = close.convert(close.bounds, to: nil).minX
        let room = closeMinX - stripMaxX
        if let r = GlobeBar.room(stripMaxX: stripMaxX, closeMinX: closeMinX) { lastRoom = r }   // the 🌍 bar's choice
        // a bar caught mid-layout measures nonsense (v1.41 logged -190 pt and squeezed the neuron to 200 pt): keep the
        // last good width then, which a later opening will confirm
        guard room >= 250, room <= 800 else {
            Log.write("bar room: \(Int(room)) pt is not a real measurement (mid-layout); the transition stays \(Int(transitionRoom)) pt")
            return
        }
        // less the small fixed space after the slide and the gaps between items
        let width = max(200, min(ModeTransitionView.preferredWidth, room - 28))
        transitionRoom = width                             // the view may not exist yet: it is made at the first switch
        if let c = transitionWidth, abs(c.constant - width) > 1 { c.constant = width }
        Log.write("bar room: \(Int(room)) pt between the mode slide and the close box; transition \(Int(width)) pt")
    }

    /// --transition-demo: open the bar and switch modes by itself, so the log shows whether the transition is seen.
    private func transitionDemo(step: Int = 0) {
        let tour: [Mode] = [.horizon, .clinical, .labs, .life, .study, .quiz, .study]
        if step == 0 { Log.write("transition demo: start"); openBar() }
        guard step < tour.count else {
            Log.write("transition demo: done")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.closeBar() }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.isPresented, !self.showingGreeting else { Log.write("transition demo: stopped"); return }
            self.selectMode(tour[step])
            self.transitionDemo(step: step + 1)
        }
    }

    /// Tap cycles which deadline is labelled.
    @objc private func horizonTapped() {
        touch()
        let n = max(deadlines.onHorizon.count, 1)
        horizonView?.focusIndex = ((horizonView?.focusIndex ?? 0) + 1) % n
        horizonView?.needsDisplay = true
    }

    @objc private func weightChanged(_ sender: NSSliderTouchBarItem) {
        touch()
        let kg = sender.slider.doubleValue
        doseView?.weightKg = kg
        sender.label = weightLabel(kg)   // constant width -- see weightLabel
        doseView?.needsDisplay = true
    }

    /// Tap the readout to cycle drugs.
    @objc private func doseTapped() {
        touch()
        doseView?.drugIndex = ((doseView?.drugIndex ?? 0) + 1) % DoseBook.drugs.count
        doseView?.needsDisplay = true
    }

    @objc private func pomoTapped() {
        touch()
        if kWardrobe, let v = pomoView {
            // a tap on the mug changes its outfit; anywhere else on the bar starts or stops a session, as always
            let tap = v.tapOnMug()
            let at = tap.x.map { String(Int($0)) } ?? "?"
            if tap.hit {
                if kFortune, v.fortuneDue {                // the first tap on the mug in a break reads her fortune
                    let n = v.readFortune()
                    Log.write("fortune: tap at x=\(at) on the mug (\(tap.how)) -> reading #\(n)")
                    return
                }
                if kDisco {
                    // the secret button: five quick taps on the mug. The first four dress it up as usual, the fifth
                    // starts the disco and gives her back what it wore before the streak began.
                    let now = CACurrentMediaTime()
                    mugTaps.append((now, Wardrobe.current))
                    mugTaps.removeAll { now - $0.t > 2.0 }
                    if mugTaps.count >= 5, let first = mugTaps.first {
                        mugTaps.removeAll()
                        Wardrobe.wear(first.before)
                        v.mascot.wear(first.before)
                        Log.write("disco: five taps on the mug at x=\(at) (\(tap.how))")
                        startDisco()
                        return
                    }
                }
                let o = Wardrobe.current.next
                Wardrobe.wear(o)
                v.mascot.dressUp(o)
                if !pomo.isRunning { v.showCaption(o.name) }
                Log.write("wardrobe: tap at x=\(at) on the mug (at \(Int(v.mascot.displayX)), \(tap.how)) -> \(o.rawValue)")
                return
            }
            Log.write("pomodoro tap at x=\(at) (\(tap.how)), mug at \(Int(v.mascot.displayX))")
        }
        pomoView?.mascot.poke()
        pomo.toggle()
        refresh()
    }

    // MARK: - Bug marks (🐞, the mode slide's last cell)

    /// Something the bar showed, for the bug marks' history (the same short words the log uses).
    private func shown(_ what: String) { barHistory.record(what) }

    /// What the bar is showing now, in the bug mark's words.
    private var bugShowing: String {
        if showingDisco { return "disco" }
        if showingGreeting { return "greeting" }
        if showingIdle { return "idle: \(currentIdleKind.rawValue)" }
        if let r = showingMoment { return "moment: \(r.key)" }
        if let k = fullGame { return "game: \(k.key)" }
        var s = "mode bar: \(mode)"
        if mode == .game && kGames { s += playingMugRun ? ", mug run" : ", game menu" }
        if kTransition && transitionView.isPlaying { s += ", transition playing" }
        if !(isPresented && fullBar?.isVisible == true) { s += ", not on screen" }
        return s
    }

    /// Layal tapped 🐞: a haptic, and ONE block in the log starting "BUG MARK #n" with what her bar showed lately and
    /// what is on it now (BugMark.text builds it: nothing personal, the front app's name only). The bar does not change.
    /// Written on the main thread like every other log line (Log.write appends synchronously; one writer, no interleaving).
    private func bugMarked() {
        touch()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        let n = BugMark.nextNumber()
        let p = PowerMonitor.read()
        let input = BugMark.inputAges()                    // keys and pointer: the tap itself resets the HID idle time
        let snap = BugSnapshot(
            number: n,
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            mode: "\(mode)", showing: bugShowing, history: barHistory.entries, now: Date(),
            frontApp: NSWorkspace.shared.frontmostApplication?.localizedName,
            barTouchesBefore: barTouches.methods.isEmpty ? nil : barTouches.touchesBefore(),   // the tap is a touch too
            sinceKey: input.key, sincePointer: input.pointer,
            batteryPercent: p.percent, onAC: p.onAC, charging: p.charging, displayAsleep: displayAsleep,
            bootedAt: BugMark.bootDate(), macAwake: ProcessInfo.processInfo.systemUptime,
            launchedAt: NSRunningApplication.current.launchDate ?? kLaunchedAt)
        Log.write(BugMark.text(snap))
        shown("bug marked (#\(n))")
    }

    // MARK: - Items

    func touchBar(_ touchBar: NSTouchBar,
                  makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        let item = NSCustomTouchBarItem(identifier: id)
        switch id {

        case kModeItem:
            if kScrollModes {
                let ms = ModeScrubber(modes: visibleModes, selected: mode)
                ms.onSelect = { [weak self] m in self?.selectMode(m) }
                ms.onBug = { [weak self] in self?.bugMarked() }    // 🐞, the slide's last cell: not a mode
                ms.scrubber.translatesAutoresizingMaskIntoConstraints = false
                ms.scrubber.widthAnchor.constraint(equalToConstant: ModeScrubber.preferredWidth).isActive = true
                ms.scrubber.heightAnchor.constraint(equalToConstant: 30).isActive = true
                modeScrubber = ms
                item.view = ms.scrubber
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Log.write("mode strip is \(Int(ms.scrubber.frame.width)) pt wide (asked for \(Int(ModeScrubber.preferredWidth)))") }
                break
            }
            let seg = NSSegmentedControl(labels: visibleModes.map { $0.glyph },
                                         trackingMode: .selectOne,
                                         target: self, action: #selector(modeChanged(_:)))
            seg.selectedSegment = visibleModes.firstIndex(of: mode) ?? 0
            // .separated is the only style that reliably renders emoji labels
            // here; .roundRect at 32pt clipped them to invisible while leaving
            // the hit areas live. 38pt is the smallest that still shows them.
            seg.segmentStyle = .separated
            for i in 0..<seg.segmentCount { seg.setWidth(38, forSegment: i) }
            item.view = seg

        case kDiscoItem:
            discoView?.stop()                              // a view from an earlier bar must not keep beating
            discoView?.onBeat = nil
            let d = DiscoView()                            // it takes its own taps (confetti): no target/action here
            d.translatesAutoresizingMaskIntoConstraints = false
            let saved = UserDefaults.standard.double(forKey: "discoWidth")
            let wc = d.widthAnchor.constraint(equalToConstant: saved > 0 ? CGFloat(saved) : DiscoView.preferredWidth)
            wc.isActive = true
            discoWidth = wc
            d.heightAnchor.constraint(equalToConstant: 30).isActive = true
            d.onBeat = { i in                              // a firm tap on the downbeats and the dabke's stomps, light ones between
                let stomp = i >= DiscoScene.dabkeBeat && i < DiscoScene.finaleBeat && (i - DiscoScene.dabkeBeat) % 4 == 3
                NSHapticFeedbackManager.defaultPerformer.perform(i % 4 == 0 || stomp ? .generic : .alignment, performanceTime: .now)
            }
            discoView = d
            item.view = d
            DispatchQueue.main.async { d.play { [weak self] in self?.endDisco() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.fitDisco(d) }

        case kExploreMenuItem:
            let v = GameMenuView()
            v.shelf = .explore
            v.translatesAutoresizingMaskIntoConstraints = false
            let w = min(max(transitionRoom, GameMenuView.preferredWidth), 410)
            v.widthAnchor.constraint(equalToConstant: w).isActive = true
            v.heightAnchor.constraint(equalToConstant: 30).isActive = true
            v.onTouch = { [weak self] in self?.touch() }
            v.onPick = { [weak self] k in self?.startGame(k) }
            item.view = v

        case kBreatheItem:
            let b = NSButton(title: "🫁", target: self, action: #selector(breatheTapped))
            b.bezelColor = NSColor(srgbRed: 0.20, green: 0.55, blue: 0.52, alpha: 1)
            b.font = .systemFont(ofSize: 15)
            item.view = b

        case kGameMenuItem:
            let v = GameMenuView()
            v.translatesAutoresizingMaskIntoConstraints = false
            // as wide as the room measured beside the mode slide (402 pt on her bar), never more than the tiles want
            let w = min(max(transitionRoom, GameMenuView.preferredWidth), 410)
            v.widthAnchor.constraint(equalToConstant: w).isActive = true
            v.heightAnchor.constraint(equalToConstant: 30).isActive = true
            v.onTouch = { [weak self] in self?.touch() }
            v.onPick = { [weak self] k in self?.startGame(k) }
            gameMenu = v
            item.view = v
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                Log.write("game menu is \(Int(v.frame.width)) pt wide (asked for \(Int(w)))\(v.window == nil ? ", NOT on the bar" : "")")
            }

        case kGameBackItem:
            let b = GameBackButton()
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: GameBackButton.preferredWidth).isActive = true
            b.heightAnchor.constraint(equalToConstant: 30).isActive = true
            b.onBack = { [weak self] in DispatchQueue.main.async { self?.backToGameMenu() } }   // after the tap: its item goes
            item.view = b

        case kMomentItem:
            momentView?.stop()
            guard let r = showingMoment, let v = makeMomentView(r) else {
                Log.write("moments: no scene for \(showingMoment?.key ?? "?")")
                DispatchQueue.main.async { [weak self] in self?.endMoment(why: "no scene") }
                return nil
            }
            // a scene that cannot take a tap would hold the whole bar with the pill hidden: never show one
            if let problem = tapViewWiringProblem(v) {
                Log.write("moments: \(r.key) is not wired: \(problem)")
                DispatchQueue.main.async { [weak self] in self?.endMoment(why: "not wired") }
                return nil
            }
            if let img = snapImage, case .snap = r { (v as? ShowsImage)?.show(image: img) }
            v.translatesAutoresizingMaskIntoConstraints = false
            let saved = UserDefaults.standard.double(forKey: "discoWidth")
            let wc = v.widthAnchor.constraint(equalToConstant: saved > 0 ? CGFloat(saved) : DiscoView.preferredWidth)
            wc.isActive = true
            momentWidth = wc
            v.heightAnchor.constraint(equalToConstant: 30).isActive = true
            v.onTap = { [weak self] in DispatchQueue.main.async { self?.endMoment(why: "a tap") } }
            v.onHaptic = { firm in NSHapticFeedbackManager.defaultPerformer.perform(firm ? .generic : .alignment, performanceTime: .now) }
            momentView = v
            item.view = v
            DispatchQueue.main.async { [weak self] in
                guard let self, self.momentView === v else { return }
                v.play { [weak self] in
                    guard let self, self.momentView === v else { return }
                    self.endMoment(why: "done")
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.fitMoment(v) }

        case kFullGameItem:
            fullGameView?.paused = true                    // a view from an earlier bar must not keep ticking
            guard let k = fullGame, let v = k.makeView() else {
                Log.write("games: no view for \(fullGame?.key ?? "?")")
                DispatchQueue.main.async { [weak self] in self?.leaveFullGame(reopen: true, why: "no view") }
                return nil
            }
            // a game that cannot take her taps would strand her at placement 1 (the pill is hidden): never show one
            if let problem = gameWiringProblem(v) {
                Log.write("games: \(k.key) is not wired: \(problem)")
                DispatchQueue.main.async { [weak self] in self?.leaveFullGame(reopen: true, why: "not wired") }
                return nil
            }
            v.translatesAutoresizingMaskIntoConstraints = false
            let saved = UserDefaults.standard.double(forKey: "discoWidth")
            let wc = v.widthAnchor.constraint(equalToConstant: saved > 0 ? CGFloat(saved) : DiscoView.preferredWidth)
            wc.isActive = true
            fullGameWidth = wc
            v.heightAnchor.constraint(equalToConstant: 30).isActive = true
            v.onTouch = { [weak self] in self?.touch() }
            // after the tap has finished: the bar that holds this view is replaced. A tap on the ‹ proves the bar is
            // up, so it always brings the menu back, even if the app thought the game had gone (never stranded at
            // placement 1, where the pill is hidden).
            v.onExit = { [weak self] in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.fullGame != nil { self.leaveFullGame(reopen: true, why: "its back button") }
                    else { Log.write("games: back button on a game already left"); self.touch(); self.openBar() }
                }
            }
            v.onHaptic = { firm in NSHapticFeedbackManager.defaultPerformer.perform(firm ? .generic : .alignment, performanceTime: .now) }
            fullGameView = v
            item.view = v
            syncMascot()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.fitFullGame(v, k) }

        case kTransitionItem:
            transitionView.removeFromSuperview()           // it may still sit in a bar that openBar replaced
            item.view = transitionView                     // constraints are set once, in the lazy initialiser
            Log.write("transition: item made, \(Int(transitionWidth?.constant ?? 0)) pt")

        case kPomoBar:
            let v = PomodoroView()
            v.engine = pomo
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: 330).isActive = true
            v.heightAnchor.constraint(equalToConstant: 28).isActive = true
            v.target = self
            v.action = #selector(pomoTapped)
            v.mascot.wear(Wardrobe.current)
            if kKeys { v.mascot.capsLock = capsOn && focusing }
            v.mascot.headphonesConnected = headphonesOn    // before the first draw: already on, no hop
            v.fortunesEnabled = kFortune && kWardrobe      // a tap on the mug, like the wardrobe
            pomoView = v
            item.view = v

        case kECGItem:
            ecgView?.stop()                     // a view from an earlier bar must not keep pulsing (double haptics)
            ecgView?.onPulse = nil
            let e = ECGGreetingView()
            e.text = greetStyle == .headsUp ? headsUpLine : greetingText()
            e.messages = greetStyle == .headsUp ? [] : greetMessages
            e.onMessagesShown = { [weak self] in
                guard let self, self.greetHasNote else { return }
                self.notes.markShown()                              // wake, unlock and screen-on within a minute count once
            }
            e.translatesAutoresizingMaskIntoConstraints = false
            e.widthAnchor.constraint(equalToConstant: ECGGreetingView.preferredWidth).isActive = true
            e.heightAnchor.constraint(equalToConstant: 30).isActive = true
            e.target = self
            e.action = #selector(greetingTapped)
            e.onPulse = { [weak self] p in self?.pulseHaptic(p) }
            ecgView = e
            item.view = e
            let style = greetStyle
            DispatchQueue.main.async { e.play(style) }
            // the real width the bar gave it, so a squeeze would show up in the log instead of being guessed at
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Log.write("greeting strip is \(Int(e.frame.width)) pt wide (asked for \(Int(ECGGreetingView.preferredWidth)))") }

        case kHorizonItem:
            let h = HorizonView()
            h.store = deadlines
            h.translatesAutoresizingMaskIntoConstraints = false
            h.widthAnchor.constraint(equalToConstant: 330).isActive = true
            h.heightAnchor.constraint(equalToConstant: 30).isActive = true
            h.target = self
            h.action = #selector(horizonTapped)
            horizonView = h
            item.view = h

        case kWeightItem:
            let sl = NSSliderTouchBarItem(identifier: kWeightItem)
            sl.slider.minValue = 2
            sl.slider.maxValue = 150
            sl.slider.doubleValue = doseView?.weightKg ?? 70
            sl.label = weightLabel(doseView?.weightKg ?? 70)
            sl.slider.isContinuous = true
            sl.target = self
            sl.action = #selector(weightChanged(_:))
            // NB: this sizes the TRACK only -- the item adds its own label and
            // padding on top, so keep it modest or the next item gets pushed
            // off the right edge entirely.
            sl.slider.translatesAutoresizingMaskIntoConstraints = false
            sl.slider.widthAnchor.constraint(equalToConstant: 150).isActive = true
            weightSlider = sl
            sl.customizationLabel = "Patient weight"
            return sl

        case kDoseItem:
            let d = DoseView()
            d.weightKg = doseView?.weightKg ?? 70
            d.drugIndex = doseView?.drugIndex ?? 0
            d.translatesAutoresizingMaskIntoConstraints = false
            d.widthAnchor.constraint(equalToConstant: 180).isActive = true
            d.heightAnchor.constraint(equalToConstant: 30).isActive = true
            d.target = self
            d.action = #selector(doseTapped)
            doseView = d
            item.view = d

        case kLabsItem:
            let ls = LabScrubber()
            ls.onSelect = { [weak self] v in
                self?.touch()
                self?.labRangeField?.stringValue = "\(v.range)  \(v.units)"
            }
            ls.scrubber.translatesAutoresizingMaskIntoConstraints = false
            ls.scrubber.widthAnchor.constraint(equalToConstant: 185).isActive = true
            labScrubber = ls
            item.view = ls.scrubber

        case kLabRange:
            let f = label("135–145  mmol/L", size: 14, weight: .medium, color: Palette.good)
            labRangeField = f; item.view = f

        case kPowerItem:
            let v = PowerMonitorView()
            v.compact = globeLayout == .compact            // before it is on screen (the classic tile is unchanged)
            let w = GlobeBar.widths(globeLayout).monitor
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: w).isActive = true
            v.heightAnchor.constraint(equalToConstant: 30).isActive = true
            v.power = PowerMonitor.read()
            powerView = v
            item.view = v
            globeMade[id] = GlobeMade(view: v, bar: touchBar, asked: w)
            syncMascot()                        // starts it running if its bar is already up

        case kQuizItem:
            let q = QuizBar(bestStreak: UserDefaults.standard.integer(forKey: "quizBestStreak"),
                            onBestStreak: { UserDefaults.standard.set($0, forKey: "quizBestStreak") })
            q.translatesAutoresizingMaskIntoConstraints = false
            q.widthAnchor.constraint(equalToConstant: QuizBar.preferredWidth).isActive = true
            q.heightAnchor.constraint(equalToConstant: 30).isActive = true
            q.onTouch = { [weak self] in self?.touch() }
            quizBar = q
            item.view = q
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Log.write("quiz is \(Int(q.frame.width)) pt wide (asked for \(Int(QuizBar.preferredWidth)))") }

        case kHelixItem:
            // the thin strip beside the Control Strip: just the helix (house/hospital use kIdleFullItem instead)
            let h = HelixView()
            h.translatesAutoresizingMaskIntoConstraints = false
            h.widthAnchor.constraint(equalToConstant: HelixView.preferredWidth).isActive = true
            h.heightAnchor.constraint(equalToConstant: 30).isActive = true
            h.onWake = { [weak self] in self?.wakeFromIdle() }
            helixView = h
            item.view = h
            addIdleLongPress(to: h)
            syncMascot()

        case kIdleFullItem:
            // the dense scenes, filling the whole bar (placement 1): still no ‹, any tap wakes it, same as the helix
            switch currentIdleKind {
            case .house:
                let v = FamilyHouseView()
                v.asIdleScreen = true
                if let h = kFakeHour { v.date = { fakeHourDate(h) } }
                v.translatesAutoresizingMaskIntoConstraints = false
                v.widthAnchor.constraint(equalToConstant: FamilyHouseView.preferredWidth).isActive = true
                v.heightAnchor.constraint(equalToConstant: 30).isActive = true
                v.onWake = { [weak self] in self?.wakeFromIdle() }
                houseIdleView = v
                item.view = v
                addIdleLongPress(to: v)
            case .hospital:
                let v = HospitalView()
                v.asIdleScreen = true
                if let h = kFakeHour { v.date = { fakeHourDate(h) } }
                v.translatesAutoresizingMaskIntoConstraints = false
                v.widthAnchor.constraint(equalToConstant: HospitalView.preferredWidth).isActive = true
                v.heightAnchor.constraint(equalToConstant: 30).isActive = true
                v.onWake = { [weak self] in self?.wakeFromIdle() }
                hospitalIdleView = v
                item.view = v
                addIdleLongPress(to: v)
            case .helix, .auto: break   // never reached: idleFull is only true for .house/.hospital
            }
            syncMascot()

        case kGameItem:
            let v = MugRunView()
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: MugRunView.preferredWidth).isActive = true
            v.heightAnchor.constraint(equalToConstant: MugRunEngine.height).isActive = true
            v.onTouch = { [weak self] in self?.touch() }
            gameView = v
            item.view = v
            syncMascot()                        // runs only while this bar is up
            // the real width the bar gave it: a squeeze should show in the log, not be guessed at
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Log.write("game is \(Int(v.frame.width)) pt wide (asked for \(Int(MugRunView.preferredWidth)))") }

        case kSkyItem:
            let v = SkyView()
            let w = GlobeBar.widths(globeLayout).sky       // it lays its two tiles out from its bounds
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: w).isActive = true
            v.heightAnchor.constraint(equalToConstant: 30).isActive = true
            if kExplore { v.onOpen = { [weak self] in self?.startGame(.twoCities) } }   // the whole bar: both cities live
            skyView = v
            item.view = v
            globeMade[id] = GlobeMade(view: v, bar: touchBar, asked: w)

        case kGreetItem:
            let f = label(greetingText(), size: 18, weight: .semibold, color: Palette.text)
            greetField = f; item.view = f
            globeMade[id] = GlobeMade(view: f, bar: touchBar, asked: 0)    // asks for its text's width (checked then)

        case kSoonItem:
            item.view = label("🩺  Clinical tools — Phase 3", size: 15, weight: .regular, color: Palette.textDim)

        case kCloseItem:
            let b = NSButton(title: "✕", target: self, action: #selector(closeBar))
            b.bezelColor = Palette.accent
            b.font = .systemFont(ofSize: 15, weight: .bold)
            item.view = b
            closeButton = b

        default: return nil
        }
        // the 🌍 check measures the room between this bar's own mode slide and close box (never an older bar's)
        if id == kModeItem || id == kCloseItem { globeMade[id] = GlobeMade(view: item.view, bar: touchBar, asked: 0) }
        return item
    }

    private func label(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = color
        return f
    }

    // MARK: - Content

    /// The greeting for now (Greeting.text), on the 🌍 bar and in the heartbeat greeting; --fake-hour sets its clock.
    private func greetingText() -> String {
        Greeting.text(hour: kFakeHour ?? Calendar.current.component(.hour, from: Date()))
    }

    // MARK: - The 🌍 bar's fit (GlobeBar.swift)

    /// Her globe bar is what is up: not a greeting, the idle screen, the disco, a moment, a full-bar game, a switch.
    private var globeBarShowing: Bool {
        isPresented && mode == .life && !showingGreeting && !showingIdle && !showingDisco && showingMoment == nil
            && fullGame == nil && !(kTransition && transitionView.isPlaying)
    }

    /// Compact or classic for the 🌍 bar built now: compact unless a compact bar already failed for this greeting in
    /// this room. UserDefaults only, so a key Ahmad deletes counts from the next opening (no relaunch).
    private func globeDecision() -> GlobeLayout {
        GlobeBar.layout(greeting: greetingText(), room: lastRoom) { UserDefaults.standard.bool(forKey: $0) }
    }

    /// The 🌍 bar just went up (or its greeting changed): in 0.6 s, the check. Only the newest one runs.
    private func scheduleGlobeCheck() {
        globeCheckGen += 1
        let gen = globeCheckGen, layout = globeLayout
        DispatchQueue.main.asyncAfter(deadline: .now() + GlobeBar.checkDelay) { [weak self, weak bar = fullBar] in
            guard let self, gen == self.globeCheckGen else { return }   // a newer bar (or greeting) has its own check
            self.checkGlobe(layout, bar: bar, again: false)
        }
    }

    /// Are the greeting, the monitor and the sky really on the bar, at the widths they asked for? One log line either
    /// way. A compact bar that did not fit is remembered (this greeting, this room) and rebuilt classic, ONCE, while it
    /// is still what she is looking at; a classic bar is only reported. A reading it cannot trust (mid-layout, an older
    /// bar's slide and close box, nothing made yet, the bar no longer shown) is never a verdict: it looks once more
    /// (GlobeBar.assess), and after that only logs.
    private func checkGlobe(_ layout: GlobeLayout, bar: NSTouchBar?, again: Bool) {
        guard globeBarShowing, let bar, bar === fullBar else {
            Log.write("globe bar: \(layout.rawValue), not checked (the bar changed before the check)")
            return
        }
        // the room, read now between THIS bar's mode slide and close box
        var controls: String?, rawRoom: CGFloat?, win: NSWindow?
        if let s = globeMade[kModeItem], s.bar === bar, let strip = s.view, let c = globeMade[kCloseItem], c.bar === bar,
           let close = c.view {
            if let w = strip.window, close.window === w {
                win = w
                rawRoom = close.convert(close.bounds, to: nil).minX - strip.convert(strip.bounds, to: nil).maxX
            } else {
                controls = "the bar is not on screen"
            }
        } else {
            controls = "its mode slide and close box are not made yet"
        }
        let room = rawRoom.flatMap { GlobeBar.room(stripMaxX: 0, closeMinX: $0) }
        if let room { lastRoom = room }                            // the next 🌍 bar's choice
        let greeting = greetingText()
        var views: [NSView?] = []
        let wants = GlobeBar.widths(layout)
        let seen: [GlobeBar.Seen] = [(kGreetItem, "greeting"), (kPowerItem, "monitor"), (kSkyItem, "sky")].map { id, name in
            guard let m = globeMade[id], m.bar === bar, let v = m.view else {
                views.append(nil)
                let asked = id == kPowerItem ? wants.monitor : (id == kSkyItem ? wants.sky : 1)
                return GlobeBar.Seen(name: name, made: false, onBar: false, width: 0, asked: asked)   // not made for this bar
            }
            views.append(v)
            let asked = id == kGreetItem ? v.intrinsicContentSize.width : m.asked
            return GlobeBar.Seen(name: name, onBar: v.window != nil, width: v.frame.width, asked: asked)
        }
        var gaps: (CGFloat, CGFloat)?
        if let g = views[0], let p = views[1], let s = views[2], win != nil, seen.allSatisfy({ $0.onBar }),
           g.window === win, p.window === win, s.window === win {
            let (gr, pr, sr) = (g.convert(g.bounds, to: nil), p.convert(p.bounds, to: nil), s.convert(s.bounds, to: nil))
            gaps = (pr.minX - gr.maxX, sr.minX - pr.maxX)
        }
        let step = GlobeBar.assess(layout, greeting: greeting, controls: controls, rawRoom: rawRoom, visible: bar.isVisible,
                                   items: seen, gaps: gaps, again: again, mayRebuild: bar !== globeRebuiltBar)
        switch step {
        case .lookAgain(let line):
            Log.write(line)
            let gen = globeCheckGen
            DispatchQueue.main.asyncAfter(deadline: .now() + GlobeBar.lookAgainDelay) { [weak self, weak bar] in
                guard let self, gen == self.globeCheckGen else { return }   // a newer bar (or greeting) has its own check
                self.checkGlobe(layout, bar: bar, again: true)
            }
        case .leave(let line):
            Log.write(line)
            shown(line)
        case .verdict(let line, let remember, let rebuild):
            Log.write(line)
            shown(line)
            // judged on a reading taken now: this greeting in this room is classic from the next 🌍 bar on
            if remember { UserDefaults.standard.set(true, forKey: GlobeBar.failureKey(greeting: greeting, room: room)) }
            guard rebuild else { return }
            openBar()                                              // a fresh bar: items(for: .life) builds it classic
            globeRebuiltBar = fullBar                              // and that one is never rebuilt again
        }
    }

    /// --open-globe: as if she tapped the pill, then chose 🌍 on the mode slide (waits for the launch greeting).
    private func openGlobeForTest(tries: Int = 0) {
        guard !showingGreeting, !showingDisco, showingMoment == nil, fullGame == nil else {
            if tries < 15 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.openGlobeForTest(tries: tries + 1) } }
            else { Log.write("open globe (test): the bar stayed busy, not opened") }
            return
        }
        Log.write("open globe (test): the pill, then 🌍")
        trayTapped()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.isPresented, !self.showingGreeting, !self.showingIdle, !self.showingDisco,
                  self.showingMoment == nil, self.fullGame == nil else { Log.write("open globe (test): the bar changed, stopped"); return }
            self.selectMode(.life)
        }
    }

    /// Something touched the bar: the idle screen waits again from now.
    private func touch() { lastInteraction = Date() }

    /// Nobody has touched the Touch Bar for kIdleSeconds and nothing is running: the idle screen. With --family the
    /// bar itself not being touched is what counts, whatever is on it (her own bar, or another app's, like Chrome's
    /// video controls); without it, as before, only her own open bar settles into the idle screen.
    private func checkIdle() {
        if showingIdle { checkIdleStillUp(); return }
        guard kIdleHelix, !showingGreeting, !showingDisco, showingMoment == nil else { return }
        guard !pomo.isRunning, gameView?.engine.phase != .running, fullGame == nil else { idleClockFrom = Date(); return }
        guard Date().timeIntervalSince(max(lastInteraction, idleClockFrom)) >= kIdleSeconds else { return }
        let ownBarUp = isPresented && fullBar?.isVisible == true
        // hears touches on any app's bar, so a tap on Chrome's controls keeps the idle screen away too
        let anywhere = kFamily && !barTouches.methods.isEmpty
        if anywhere {
            guard barTouches.secondsSinceTouch() >= kIdleSeconds else { return }
        }
        if !ownBarUp {
            // isPresented goes stale when the SYSTEM closes the bar (its close box, another app...): without
            // --family the idle screen never pops a bar back up that she has put away
            guard anywhere else {
                if !idleHeldBackLogged { idleHeldBackLogged = true; Log.write("idle: held back, the bar is not on screen") }
                return
            }
            if let why = idleTakeoverBlocker() {
                if !idleHeldBackLogged { idleHeldBackLogged = true; Log.write("idle: held back, \(why)") }
                return
            }
            isPresented = false                            // stale if the system closed her bar: nothing to minimize
        }
        idleTookBar = !ownBarUp
        showingIdle = true
        currentIdleKind = pickIdleScreen()
        Log.write("idle: \(currentIdleKind.rawValue)\(idleTookBar ? " (took the bar: untouched for \(Int(kIdleSeconds)) s)" : "")")
        shown("idle: \(currentIdleKind.rawValue)\(idleTookBar ? " (took the bar)" : "")")
        openBar()
    }

    /// Never take the bar from another app over a closed lid, the lock screen or a video call.
    private func idleTakeoverBlocker() -> String? {
        if !Self.builtInDisplayOn() { return "the lid is closed or the screen is asleep" }
        if screenLocked || Self.screenIsLocked() { return "the screen is locked" }
        if callCamera.cameraOn { return "a camera is on" }
        return nil
    }

    /// The idle screen is up as far as we know: if the system has put it away (another app took the bar, its close
    /// box), let go of it, so the next idle can come.
    private func checkIdleStillUp() {
        guard Date().timeIntervalSince(idleOpenedAt) > 2, fullBar?.isVisible != true else { return }
        Log.write("idle: \(currentIdleKind.rawValue) was put away by the system")
        shown("idle: \(currentIdleKind.rawValue) was put away by the system")
        showingIdle = false
        idleTookBar = false
        isPresented = false
        idleClockFrom = Date()                             // not a touch of hers: the idle waits from now
        syncMascot()
    }

    /// What she has pinned (UserDefaults "idleScreen.kind"), or .auto to keep rotating.
    private var idleScreenPick: IdleScreenKind {
        get { IdleScreenKind(rawValue: UserDefaults.standard.string(forKey: "idleScreen.kind") ?? "") ?? .auto }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "idleScreen.kind") }
    }

    /// Which idle screen to show now: her pin, or the next turn of the rotation (--family only; always the helix
    /// otherwise, since the house and the hospital are built for this but never shown without it).
    private func pickIdleScreen() -> IdleScreenKind {
        guard kFamily else { return .helix }
        let pinned = idleScreenPick
        guard pinned == .auto else { return pinned }
        let cycle = IdleScreenKind.autoCycle
        let i = UserDefaults.standard.integer(forKey: "idleScreen.autoIndex")
        UserDefaults.standard.set(i + 1, forKey: "idleScreen.autoIndex")
        return cycle[((i % cycle.count) + cycle.count) % cycle.count]
    }

    /// A long press on the idle screen: pin the next kind (cycling past auto), and show it right away.
    private func cycleIdleScreen() {
        guard showingIdle else { return }
        let next = idleScreenPick.next
        idleScreenPick = next
        currentIdleKind = next == .auto ? pickIdleScreen() : next
        Log.write("idle: pinned to \(next.rawValue)\(next == .auto ? " (showing \(currentIdleKind.rawValue))" : "")")
        openBar()
    }

    /// A long press (0.6 s) anywhere on the idle screen pins the next kind; a plain tap still falls through to its
    /// own action (wakeFromIdle) since a gesture recognizer that does not recognize never consumes the click.
    private func addIdleLongPress(to view: NSView) {
        let g = NSPressGestureRecognizer(target: self, action: #selector(idleLongPressed(_:)))
        g.minimumPressDuration = 0.6
        view.addGestureRecognizer(g)
    }

    @objc private func idleLongPressed(_ g: NSPressGestureRecognizer) {
        guard g.state == .began else { return }
        cycleIdleScreen()
    }

    /// A tap on the idle screen: back to wherever she was. If it took the bar from another app (or from the Control
    /// Strip), the bar goes back to that, not to her own bar.
    private func wakeFromIdle() {
        guard showingIdle else { return }
        showingIdle = false
        touch()
        if idleTookBar {
            idleTookBar = false
            Log.write("idle: woke up, the bar goes back to what was there")
            shown("idle: woke up, the bar goes back to what was there")
            putBarAway()
            return
        }
        Log.write("idle: woke up")
        shown("idle: woke up")
        openBar()
    }

    private func onTick() {
        checkIdle()
        checkFullGame()
        if kExplore { checkBreak() }
        if kMoments {
            checkMoment()
            if SpecialDay.countdownStarts(Date()) {
                requestMoment(.newYear(year: Calendar.current.component(.year, from: Date()) + 1, countdown: true))
            }
            if kFamily { checkFamilyLunch(); checkGoodNight(); checkMountainTrip() }
        }
        pomo.update()
        updateDoctor()
        if doctorPill == nil { trayButton.title = pillGlyph() }      // the doctor draws herself
        if isPresented { refresh() }
        updater?.tick { quietInputs() }                    // reads the inputs only while an update is staged
        // NO periodic Control Strip re-claim. v1.2 re-asserted the slot every
        // 5s to win it back from Apple's Now Playing widget -- and won, which
        // broke Safari's media-aware Touch Bar: with a video playing it was
        // left with nothing but back/forward. It also made the moon vanish and
        // slide back in 0-5s after opening the bar. Now Playing gets the slot
        // while media plays; we re-claim only on our own close and on wake.
        // Never fight Apple's own Control Strip items for space.
    }

    /// What a self-update needs to know before it restarts her bar (UpdateRules.quietDecision decides).
    private func quietInputs() -> QuietInputs {
        let p = PowerMonitor.read()
        return QuietInputs(busy: updateBlocker(), cameraOn: callCamera.cameraOn,
                           secondsSinceBarTouch: untouchedBar(),
                           hidIdle: BarTouchWatch.hidIdle(),
                           displayAsleep: displayAsleep || CGDisplayIsAsleep(CGMainDisplayID()) != 0,
                           onAC: p.onAC, batteryPercent: p.percent)
    }

    /// How long the Touch Bar has been untouched, as far as this process can know. With no touch seen since launch, a
    /// touch before it is unknown, not "never": the longer of the time since launch and the HID idle time (a Touch Bar
    /// touch resets that too), so a version that restarts often can still be updated while nobody is at the Mac.
    private func untouchedBar() -> TimeInterval {
        let seen = barTouches.secondsSinceTouch()
        if seen.isFinite { return seen }
        return max(CACurrentMediaTime() - kLaunchedAwake, BarTouchWatch.hidIdle() ?? 0)
    }

    /// Something running that a self-update must never cut short (nil: nothing is).
    private func updateBlocker() -> String? {
        if showingGreeting { return "the greeting" }
        if showingDisco { return "the disco" }
        if showingMoment != nil { return "a moment" }
        if fullGame != nil { return "a game on the whole bar" }
        if gameView?.engine.phase == .running { return "a Mug Run" }
        if kTransition && transitionView.isPlaying { return "a mode switch" }
        if pomo.isRunning { return "a focus session" }
        return nil
    }

    private func refresh() {
        if kKeys { pomoView?.mascot.capsLock = capsOn && focusing }   // a state: shouting only while it lasts (no-op unless it changes)
        let power = PowerMonitor.read()
        let fresh = Date().timeIntervalSince(lastRefresh) < 5
        lastRefresh = Date()
        if PowerMonitor.noteTransition(power), !power.onAC {
            // mains just dropped — make sure she notices
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            if fresh { powerView?.offGrid(); Log.write("mains lost: OFF GRID flash") }
            else { Log.write("mains lost while the bar was closed: no flash") }
        }
        var shown = power
        if let f = kFakeBattery { shown = PowerState(percent: f, onAC: false, charging: false, minutesRemaining: max(1, f * 3)) }
        powerView?.power = shown
        pomoView?.mascot.lowBattery = !shown.onAC && shown.percent <= 15
        skyView?.refreshIfNeeded()
        let greeting = greetingText()
        if let f = greetField, f.stringValue != greeting {
            f.stringValue = greeting
            if globeBarShowing { scheduleGlobeCheck() }    // a new hour's greeting may be wider: does all still fit?
        }
        if !showingGreeting { pomoView?.needsDisplay = true }
        horizonView?.needsDisplay = true
    }
}

if CommandLine.arguments.contains("--probe") {
    let caps = TouchBarBridge.capabilities()
    for k in caps.keys.sorted() { print("\(k): \(caps[k]! ? "YES" : "no")") }
    let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    print("LoulouBar: v\(v)")
    print("tz: \(TimeZone.current.identifier)")
    print("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("power: \(PowerMonitor.read().display)")
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
