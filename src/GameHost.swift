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
func gameWiringProblem(_ v: BarGameView) -> String? { tapViewWiringProblem(v) }

extension GameKind {
    /// The games this build can play (the 🎮 menu shows only these).
    static var playable: [GameKind] { playable(.games) }
    /// A shelf's tiles: its kinds this run enables and this build has.
    static func playable(_ shelf: GameShelf) -> [GameKind] {
        (shelf == .games ? games : explore).filter { enabled.contains($0) && ($0 == .mugRun || $0.isBuilt) }
    }

    /// A full-bar view this build has.
    var isBuilt: Bool { self != .mugRun }

    /// A fresh full-bar view (nil for Mug Run, which plays in the 🎮 bar itself), made with its plain init().
    func makeView() -> BarGameView? {
        switch self {
        case .germs: return GermSmashView()
        case .labSort: return LabSortView()
        case .memory: return MemoryView()
        case .ambulance: return AmbulanceView()
        case .anatomy: return AnatomyView()
        case .piano: return PianoView()
        case .breathe: return BreatheView()
        case .twoCities: return TwoCitiesView()
        case .coffee: return CoffeeRushView()
        case .manakish: return ManakishView()
        case .familyPhoto: return FamilyPhotoView()
        case .familyLunch: return SundayLunchView()
        case .mountainTrip: return MountainTripView()
        case .mugRun: return nil
        }
    }
}

extension GermSmashView: BarGame {}
extension LabSortView: BarGame {}
extension MemoryView: BarGame {}
