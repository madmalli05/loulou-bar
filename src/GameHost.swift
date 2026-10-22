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

extension GameKind {
    /// The games this build can play (the menu shows only these).
    static var playable: [GameKind] { allCases.filter { $0 == .mugRun || $0.isBuilt } }

    /// A full-bar game whose view is in this build.
    var isBuilt: Bool {
        switch self {
        case .germs, .heartbeat, .labSort, .memory: return true
        case .mugRun: return false
        }
    }

    /// A fresh view for a full-bar game (nil for Mug Run, which plays in the 🎮 bar itself).
    func makeView() -> BarGameView? {
        switch self {
        case .germs: return GermSmashView()
        case .heartbeat: return HeartbeatView()
        case .labSort: return LabSortView()
        case .memory: return MemoryView()
        case .mugRun: return nil
        }
    }
}

extension GermSmashView: BarGame {}
extension HeartbeatView: BarGame {}
extension LabSortView: BarGame {}
extension MemoryView: BarGame {}
