import Cocoa

// ===========================================================================
// What the app needs from a game that takes over the whole bar (--games). Each game's view conforms below, so
// main.swift and the menu only ever see this.
// ===========================================================================

protocol BarGame: AnyObject {
    /// No timers at all while paused: the app sets it whenever the game is not what she is looking at.
    var paused: Bool { get set }
    /// The ‹ on the game's left end: back to the menu.
    var onExit: (() -> Void)? { get set }
    /// Every tap (the bar's idle clock).
    var onTouch: (() -> Void)? { get set }
    /// A haptic on the trackpad: true = firm, false = light.
    var onHaptic: ((Bool) -> Void)? { get set }
    /// Frames drawn so far: the proof on the real bar that the game is on screen (an item too wide for the bar is
    /// silently left out, and draws nothing).
    var framesDrawn: Int { get }
}

typealias BarGameView = NSView & BarGame

/// What is wrong with a game view as the app built it, or nil if it can take her taps. A Touch Bar game is an NSButton
/// whose action does all the work (the ‹ included), so a button left without its action takes every tap and does
/// nothing: v1.38's Heartbeat. `HeartbeatView()` ran the plain init() every button inherits, never its own
/// `convenience init(defaults: = .standard)` (Swift prefers an exact match to one that needs a default argument), so its
/// setup never ran; the preview built it with `defaults:` and never saw it. With the pill hidden at placement 1 she was
/// stuck until she closed the lid. The app checks every game it builds; the preview checks them exactly as the app
/// builds them (gamemenu.swift).
func gameWiringProblem(_ v: BarGameView) -> String? {
    guard let b = v as? NSButton else { return "not a button (a plain view never gets Touch Bar taps)" }
    if b.action == nil { return "no action (its setup never ran)" }
    if b.target !== b { return "its action goes elsewhere" }
    if b.isBordered { return "still the system's bordered button (its setup never ran)" }
    return nil
}

extension GameKind {
    /// The games this build can play (the menu shows only these).
    static var playable: [GameKind] { allCases.filter { $0 == .mugRun || $0.isBuilt } }

    /// A full-bar game whose view is in this build.
    var isBuilt: Bool {
        switch self {
        case .germs, .labSort, .memory: return true
        case .mugRun: return false
        }
    }

    /// A fresh view for a full-bar game (nil for Mug Run, which plays in the 🎮 bar itself).
    func makeView() -> BarGameView? {
        switch self {
        case .germs: return GermSmashView()
        case .labSort: return LabSortView()
        case .memory: return MemoryView()
        case .mugRun: return nil
        }
    }
}

extension GermSmashView: BarGame {}
extension LabSortView: BarGame {}
extension MemoryView: BarGame {}
