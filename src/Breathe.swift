import Cocoa

// ===========================================================================
// Breathe: a breathing coach on the whole Touch Bar, for her study breaks (the 🫁 button in a pomodoro break, the
// Explore menu).
//
// A pair of big pink lungs in the middle of the bar fill and empty with the rhythm (a sinusoidal ease, so the turn
// from in to out is soft); the air going in is a soft glow travelling down the trachea into the bronchi (out again,
// warmer, on the out-breath), and the whole bar's air drifts toward them as she breathes in. The guide on their left
// says what to do, the count ticking ("Breathe in… 4", "Hold… 7", "Breathe out… 8"), over a map of the round. Three
// rhythms, cycled by the chip at the right end: 4-7-8, box breathing 4-4-4-4, and calm 5.5 s in / 5.5 s out. Four
// rounds (the dots right of the lungs), then "Nice. 😌" and the mug on its cushion at the left (eyes closed while she
// breathes, breathing along) relaxes; a tap goes on for four more. A tap anywhere else pauses or resumes; the ‹ (the
// first 28 pt) leaves at any time. A light trackpad tap marks every phase change.
//
// Anatomy, for the med student: a frontal view, so HER right lung is on the bar's left (three lobes: the horizontal
// and oblique fissures; the shorter, wider, steeper main bronchus) and her left lung on the bar's right (two lobes,
// a little smaller, the cardiac notch with the lingula under it; the longer, more horizontal bronchus).
//
//   BreathPattern  the rhythms: phases and their lengths
//   BreathCoach    the pure timeline: no clock of its own (every call takes the time), events out
//   BreathLayout   where everything sits for a width (572...1000 pt), and what a tap at x means
//   BreathArt      pure drawing: a moment in, pixels out
//   BreatheView    the NSButton on the bar (the whole bar: the host presents it with placement 1)
//
// Cost: frames (60 fps) only while she is breathing and for the 2.5 s of "Nice"; nothing at all while she has paused
// it, once a set is done and settled, before it is on the bar, or while the host has paused it (off screen). Every
// position comes from the breathing clock (elapsed time), never from a count of frames, so the frame rate changes how
// smooth it looks, never how fast it goes.
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

enum BreathStep: Equatable {
    case inhale, hold, exhale
    /// Holding with the lungs empty (box breathing's fourth side).
    case rest

    var word: String {
        switch self {
        case .inhale: return "Breathe in…"
        case .hold, .rest: return "Hold…"
        case .exhale: return "Breathe out…"
        }
    }
}

struct BreathPhase: Equatable {
    let step: BreathStep
    let length: Double
    init(_ step: BreathStep, _ length: Double) { self.step = step; self.length = length }
}

enum BreathPattern: String, CaseIterable {
    // the raw values are saved (UserDefaults "breathe.pattern")
    case fourSevenEight = "478", box = "box", calm = "calm"

    var phases: [BreathPhase] {
        switch self {
        case .fourSevenEight: return [BreathPhase(.inhale, 4), BreathPhase(.hold, 7), BreathPhase(.exhale, 8)]
        case .box:            return [BreathPhase(.inhale, 4), BreathPhase(.hold, 4), BreathPhase(.exhale, 4), BreathPhase(.rest, 4)]
        case .calm:           return [BreathPhase(.inhale, 5.5), BreathPhase(.exhale, 5.5)]
        }
    }

    /// One round, in seconds.
    var cycle: Double { phases.reduce(0) { $0 + $1.length } }

    /// What the chip says.
    var chip: String {
        switch self {
        case .fourSevenEight: return "4-7-8"
        case .box:            return "Box 4-4-4-4"
        case .calm:           return "Calm 5.5"
        }
    }

    /// The guide's line while a new rhythm settles in (after a tap on the chip).
    var title: String {
        switch self {
        case .fourSevenEight: return "4-7-8 breathing"
        case .box:            return "Box breathing"
        case .calm:           return "Calm breathing"
        }
    }

    /// For the log.
    var logName: String {
        switch self {
        case .fourSevenEight: return "4-7-8"
        case .box:            return "box 4-4-4-4"
        case .calm:           return "calm 5.5/5.5"
        }
    }

    /// The chip's order.
    var next: BreathPattern {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

// MARK: - The timeline

/// Everything a frame shows, for one moment.
struct BreathMoment: Equatable {
    var state: BreathCoach.State
    var pattern: BreathPattern
    var reason: BreathCoach.Reason
    /// The first seconds of a set: "Get comfy…" (or the new rhythm's name).
    var leadIn: Bool
    /// The round in progress, 1...rounds (`rounds` once the set is done).
    var round: Int
    /// Rounds finished in this set.
    var roundsDone: Int
    /// The phase in progress (nil in the lead-in, before the start and once the set is done).
    var step: BreathStep?
    var phaseIndex: Int
    var phaseLength: Double
    var phaseElapsed: Double
    /// The guide's count: it ticks down from the phase's length to 1 (calm's 5.5 s is five ticks of 1.1 s).
    var count: Int
    /// Seconds since the count last changed (its little pop).
    var countAge: Double
    /// How full the lungs are: 0 empty ... 1 full.
    var volume: CGFloat
    /// How fast the air moves now, 0 ... 1 (0 at the turns and in the holds).
    var flow: CGFloat
    /// 0 ... 1 through the round (the breath map's dot).
    var cyclePosition: Double
    /// Seconds since "Nice" (nil before the set is done).
    var doneAge: Double?
}

/// The pure breathing timeline. No clock of its own: every call takes the time, so the preview runs whole sessions
/// in virtual time. Breathing time stops while she has paused it (a tap) or while the view is off the bar (frozen).
final class BreathCoach {

    enum State: Equatable {
        case ready        // made, not started (it starts when it lands on the bar)
        case breathing    // the lead-in, then the rounds
        case paused       // her tap: everything holds still
        case done         // the rounds are over: "Nice. 😌" (a tap goes on)
    }

    /// Why the current set began: what the lead-in says.
    enum Reason: Equatable { case first, pattern, again }

    enum Event: Equatable {
        case started(BreathPattern)
        case phase(BreathStep, round: Int)      // a phase began (the light haptic)
        case round(Int)                         // a round finished (in this set)
        case done(rounds: Int)                  // the set is over
        case paused
        case resumed
    }

    static let rounds = 4
    static let leadIn: Double = 2.0
    /// "Nice": the lungs settle, the mug relaxes, sparkles. Then nothing moves.
    static let settle: Double = 2.5
    /// The lungs' volume once she has finished: a quiet, natural breath held loosely.
    static let restingVolume: CGFloat = 0.25

    private(set) var pattern: BreathPattern
    private(set) var state: State = .ready
    private(set) var reason: Reason = .first
    /// The moment it was last moved on to (the view draws that moment).
    private(set) var clock: Double = 0
    /// Rounds finished in this set, and since it began (for the log).
    private(set) var setRounds = 0
    private(set) var totalRounds = 0
    /// When the set finished, on the caller's clock (nil before).
    private(set) var doneAt: Double?
    /// Off the bar: breathing time does not pass.
    private(set) var frozen = false

    /// Breathing time in this set (pauses excluded) = banked + (now - runSince) while it runs.
    private var banked: Double = 0
    private var runSince: Double?
    /// Phase starts already announced in this set (an index over rounds x phases; the last one is the end).
    private var announced = 0

    init(pattern: BreathPattern = .fourSevenEight) { self.pattern = pattern }

    // MARK: Time

    /// Breathing time into the set at `t` (the lead-in included).
    func active(at t: Double) -> Double { banked + (runSince.map { max(0, t - $0) } ?? 0) }

    private var perRound: Int { pattern.phases.count }
    private var boundaryCount: Int { Self.rounds * perRound }

    /// When the k-th phase of the set begins (k = round x phases + phase), on the breathing clock; k = rounds x
    /// phases is the end of the set. Whole multiples of the lengths, so every phase lasts exactly its length.
    func boundary(_ k: Int) -> Double {
        let n = perRound
        let r = k / n, i = k % n
        var t = Self.leadIn + Double(r) * pattern.cycle
        for j in 0..<i { t += pattern.phases[j].length }
        return t
    }

    /// The whole set (lead-in + every round), on the breathing clock.
    var setLength: Double { boundary(boundaryCount) }

    var isRunning: Bool { runSince != nil }

    /// Moves the timeline on to `t`: phase changes, finished rounds, the end of the set.
    @discardableResult
    func advance(to t: Double) -> [Event] {
        clock = max(clock, t)
        guard state == .breathing, runSince != nil else { return [] }
        let a = active(at: t)
        var events: [Event] = []
        while announced <= boundaryCount, boundary(announced) <= a + 1e-9 {
            let k = announced
            announced += 1
            if k > 0 && k % perRound == 0 {
                setRounds += 1; totalRounds += 1
                events.append(.round(setRounds))
            }
            if k == boundaryCount {
                // the end lands between two frames: put "Nice" where it really fell
                let end = boundary(k)
                doneAt = runSince! + (end - banked)
                banked = end
                runSince = nil
                state = .done
                events.append(.done(rounds: setRounds))
                break
            }
            events.append(.phase(pattern.phases[k % perRound].step, round: k / perRound + 1))
        }
        return events
    }

    /// Starts the first set (the view calls it when it lands on the bar).
    @discardableResult
    func begin(at t: Double) -> [Event] {
        guard state == .ready else { return [] }
        return startSet(at: t, reason: .first)
    }

    /// A tap that is not the ‹ or the chip: pauses or resumes; once a set is done, four more rounds.
    @discardableResult
    func tap(at t: Double) -> [Event] {
        var events = advance(to: t)
        switch state {
        case .ready:
            events += startSet(at: t, reason: .first)
        case .breathing:
            banked = active(at: t)
            runSince = nil
            state = .paused
            events.append(.paused)
        case .paused:
            state = .breathing
            if !frozen { runSince = t }
            events.append(.resumed)
        case .done:
            events += startSet(at: t, reason: .again)
        }
        return events
    }

    /// The chip: the next rhythm, from its own lead-in.
    @discardableResult
    func setPattern(_ p: BreathPattern, at t: Double) -> [Event] {
        _ = advance(to: t)
        pattern = p
        return startSet(at: t, reason: .pattern)
    }

    /// Off the bar (the host paused the view): breathing time stops until thaw().
    func freeze(at t: Double) {
        guard !frozen else { return }
        _ = advance(to: t)
        if let r = runSince { banked += max(0, t - r); runSince = nil }
        frozen = true
    }

    /// Back on the bar: it goes on where it was.
    func thaw(at t: Double) {
        guard frozen else { return }
        frozen = false
        clock = max(clock, t)
        if state == .breathing { runSince = t }
    }

    private func startSet(at t: Double, reason r: Reason) -> [Event] {
        reason = r
        state = .breathing
        banked = 0
        runSince = frozen ? nil : t
        announced = 0
        setRounds = 0
        doneAt = nil
        clock = max(clock, t)
        return [.started(pattern)]
    }

    /// Is anything moving at `t`? (The view runs frames only then.)
    func isAnimating(at t: Double) -> Bool {
        guard !frozen else { return false }
        switch state {
        case .breathing: return true
        case .done: return t < (doneAt ?? -.infinity) + Self.settle
        case .ready, .paused: return false
        }
    }

    // MARK: What a frame shows

    func moment(at t: Double) -> BreathMoment {
        let a = state == .ready ? 0 : active(at: t)
        var m = BreathMoment(state: state, pattern: pattern, reason: reason, leadIn: false, round: 1, roundsDone: setRounds,
                             step: nil, phaseIndex: 0, phaseLength: 0, phaseElapsed: 0, count: 0, countAge: 0,
                             volume: 0, flow: 0, cyclePosition: 0, doneAge: nil)
        switch state {
        case .ready:
            m.leadIn = true
            return m
        case .done:
            m.round = Self.rounds
            m.roundsDone = Self.rounds
            m.cyclePosition = 1
            let age = max(0, t - (doneAt ?? t))
            m.doneAge = age
            m.volume = Self.restingVolume * smooth(age / Self.settle)
            return m
        case .breathing, .paused:
            break
        }
        guard a >= Self.leadIn else {
            m.leadIn = true
            return m
        }
        let u = a - Self.leadIn
        let r = min(Int(u / pattern.cycle), Self.rounds - 1)
        var within = u - Double(r) * pattern.cycle
        m.round = r + 1
        m.roundsDone = r
        m.cyclePosition = min(1, within / pattern.cycle)
        var i = 0
        while i < pattern.phases.count - 1, within >= pattern.phases[i].length {
            within -= pattern.phases[i].length
            i += 1
        }
        let ph = pattern.phases[i]
        let e = min(max(within, 0), ph.length)
        m.step = ph.step
        m.phaseIndex = i
        m.phaseLength = ph.length
        m.phaseElapsed = e
        let ticks = max(1, Int(ph.length))
        let tick = ph.length / Double(ticks)
        let gone = min(ticks - 1, Int(e / tick + 1e-9))
        m.count = ticks - gone
        m.countAge = e - Double(gone) * tick
        let p = CGFloat(e / ph.length)
        switch ph.step {
        case .inhale: m.volume = 0.5 - 0.5 * cos(.pi * p)
        case .hold:   m.volume = 1
        case .exhale: m.volume = 0.5 + 0.5 * cos(.pi * p)
        case .rest:   m.volume = 0
        }
        m.flow = ph.step == .inhale || ph.step == .exhale ? sin(.pi * p) : 0
        return m
    }

    /// The round in progress (for the log).
    var round: Int { moment(at: clock).round }

    private func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }
}

// MARK: - Where things sit

/// The bar from left to right: the ‹ (28 pt), then one group in the middle (the mug on its cushion, the guide, the
/// lungs on the bar's midline, the round dots), and the rhythm's chip at the right end. The air fills the rest.
/// Everything from the width, 572 ... 1000 pt.
struct BreathLayout {
    static let backWidth: CGFloat = 28
    static let height: CGFloat = 30
    static let chipWidth: CGFloat = 98
    /// The lungs' half-width when full (the pair is drawn about the midline).
    static let lungsHalf: CGFloat = 33

    let width: CGFloat
    let mugX: CGFloat
    let lungsX: CGFloat
    let guide: NSRect
    let dots: NSRect
    let chip: NSRect

    init(width w: CGFloat) {
        width = w
        chip = NSRect(x: (w - 5 - Self.chipWidth).rounded(), y: 4, width: Self.chipWidth, height: 22)
        lungsX = (w / 2).rounded()
        let gw = BreathArt.guideWidth
        guide = NSRect(x: (lungsX - Self.lungsHalf - 20 - gw).rounded(), y: 0, width: gw, height: Self.height)
        // the mug on its cushion, just left of the guide: she sees it breathing along beside the words
        mugX = guide.minX - 23
        dots = NSRect(x: lungsX + Self.lungsHalf + 20, y: 0, width: CGFloat(BreathCoach.rounds - 1) * BreathArt.dotGap + 6, height: Self.height)
    }

    func isBack(_ x: CGFloat) -> Bool { x < Self.backWidth }
    /// The chip, and a little room around it to the bar's end.
    func isChip(_ x: CGFloat) -> Bool { x >= chip.minX - 8 }

    enum Target: Equatable { case back, chip, bar }
    func target(at x: CGFloat?) -> Target {
        guard let x else { return .bar }        // no position: never the ‹ by accident
        return isBack(x) ? .back : (isChip(x) ? .chip : .bar)
    }
}

// MARK: - The drawing

enum BreathArt {

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    // the calm night: deep indigo, pastels on it
    static let skyTop    = rgb(0.035, 0.025, 0.095)
    static let skyBottom = rgb(0.085, 0.045, 0.165)
    static let aqua      = rgb(0.62, 0.90, 1.00)      // the in-breath: fresh air
    static let lavender  = rgb(0.80, 0.72, 1.00)      // holding full
    static let peach     = rgb(1.00, 0.76, 0.70)      // the out-breath: warm air
    static let mist      = rgb(0.70, 0.68, 0.86)      // holding empty
    static let ember     = rgb(1.00, 0.66, 0.42)      // the air going out, seen in the airway
    static let pink      = rgb(1.00, 0.66, 0.80)
    static let gold      = rgb(1.00, 0.86, 0.45)

    static func color(_ s: BreathStep?) -> NSColor {
        switch s {
        case .inhale: return aqua
        case .hold:   return lavender
        case .exhale: return peach
        case .rest:   return mist
        case nil:     return lavender
        }
    }

    // the guide
    static let wordFont  = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let countFont = NSFont.systemFont(ofSize: 14.5, weight: .bold)
    static let smallFont = NSFont.systemFont(ofSize: 8.5, weight: .medium)
    static let chipFont  = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
    static let dotGap: CGFloat = 9

    static let leadInLine = "Get comfy…"
    static let againLine = "Once more…"
    static let niceLine = "Nice. 😌"
    static let pausedLine = "Paused"

    /// Every line the guide can say (the harness checks they all fit the guide's room).
    static var guideLines: [String] {
        var all = [leadInLine, againLine, niceLine, pausedLine] + BreathPattern.allCases.map(\.title)
        for s in [BreathStep.inhale, .hold, .exhale] { all.append(s.word + "  8") }
        return all
    }

    /// The guide's room: as wide as its longest line.
    static let guideWidth: CGFloat = {
        let words = [BreathStep.inhale, .hold, .exhale].map { width($0.word, wordFont) + 5 + width("8", countFont) }
        let lines = [leadInLine, againLine, niceLine, pausedLine].map { width($0, wordFont) } + BreathPattern.allCases.map { width($0.title, wordFont) }
        return ((words + lines).max() ?? 110).rounded(.up) + 2
    }()

    static func width(_ s: String, _ f: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }

    static func draw(_ m: BreathMoment, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let L = BreathLayout(width: b.width)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: b.width, height: b.height)).addClip()

        let dim: CGFloat = m.state == .paused ? 0.55 : 1
        drawBackground(m, L, height: b.height)
        drawMotes(m, L, dim: dim)
        drawLungs(m, at: L.lungsX, dim: dim)
        drawGuide(m, L)
        drawDots(m, L)
        drawChip(m.pattern, L)
        drawMug(m, L)
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: BreathLayout.backWidth, height: BreathLayout.height))
    }

    // MARK: The night

    private static func drawBackground(_ m: BreathMoment, _ L: BreathLayout, height h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let wall = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [skyTop.cgColor, skyBottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsAfterEndLocation])
        // a soft pink halo behind the lungs, a little brighter and wider as they fill
        let v = m.volume
        let c = CGPoint(x: L.lungsX, y: 16)
        let halo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [pink.withAlphaComponent(0.13 + 0.10 * v).cgColor, pink.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 1])!
        g.saveGState()
        g.translateBy(x: c.x, y: c.y); g.scaleBy(x: 1, y: 0.42); g.translateBy(x: -c.x, y: -c.y)
        g.drawRadialGradient(halo, startCenter: c, startRadius: 0, endCenter: c, endRadius: 70 + 18 * v, options: [])
        g.restoreGState()
    }

    // MARK: The air: soft motes all along the bar that drift toward the lungs as she breathes in

    /// A fixed pseudo-random number for mote i, property k (the same picture every frame, every run).
    static func hash(_ i: Int, _ k: Int) -> CGFloat {
        var z = UInt64(truncatingIfNeeded: i &* 7919 &+ k &* 104729 &+ 1013)
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        z = z ^ (z >> 31)
        return CGFloat(Double(z >> 11) / Double(1 << 53))
    }

    static let moteColors = [aqua, pink, lavender, peach]

    /// Where mote i is when the lungs hold volume v, and how strongly it shows (nil: none).
    static func mote(_ i: Int, _ L: BreathLayout, volume v: CGFloat) -> (p: CGPoint, r: CGFloat, alpha: CGFloat, color: NSColor) {
        let x0 = BreathLayout.backWidth + 4, x1 = L.width - 3
        let bx = x0 + (x1 - x0) * hash(i, 0)
        let by = 3 + 24 * hash(i, 1)
        let pull = 0.13 + 0.06 * hash(i, 2)
        let x = L.lungsX + (bx - L.lungsX) * (1 - pull * v)
        let y = by + (15.5 - by) * 0.10 * v
        let p = CGPoint(x: x, y: y)
        // quiet near the words, the chip, the dots, the mug and the lungs themselves
        let keep: [NSRect] = [L.guide.insetBy(dx: -6, dy: 0), L.chip.insetBy(dx: -6, dy: -4), L.dots.insetBy(dx: -6, dy: 0),
                              NSRect(x: 0, y: 0, width: BreathLayout.backWidth + 2, height: 30),
                              NSRect(x: L.mugX - 16, y: 0, width: 32, height: 30),
                              NSRect(x: L.lungsX - BreathLayout.lungsHalf - 4, y: 0, width: 2 * BreathLayout.lungsHalf + 8, height: 30)]
        var d = CGFloat.infinity
        for k in keep {
            let dx = max(k.minX - x, 0, x - k.maxX), dy = max(k.minY - y, 0, y - k.maxY)
            d = min(d, (dx * dx + dy * dy).squareRoot())
        }
        let fade = min(1, d / 12)
        let alpha = (0.16 + 0.26 * hash(i, 3)) * fade * fade
        return (p, 0.55 + 0.75 * hash(i, 4), alpha, moteColors[Int(hash(i, 5) * 4) % 4])
    }

    static func moteCount(width w: CGFloat) -> Int { Int(w / 14) }

    private static func drawMotes(_ m: BreathMoment, _ L: BreathLayout, dim: CGFloat) {
        for i in 0..<moteCount(width: L.width) {
            let s = mote(i, L, volume: m.volume)
            guard s.alpha > 0.01 else { continue }
            // a touch brighter while the air moves
            s.color.withAlphaComponent(s.alpha * dim * (0.8 + 0.35 * m.flow)).setFill()
            NSBezierPath(ovalIn: NSRect(x: s.p.x - s.r, y: s.p.y - s.r, width: 2 * s.r, height: 2 * s.r)).fill()
        }
    }

    // MARK: The lungs (x about the midline, y down from the bar's top edge)

    static let lungTop    = rgb(1.00, 0.80, 0.88)
    static let lungBottom = rgb(0.96, 0.52, 0.70)
    static let lungEdge   = rgb(0.52, 0.12, 0.34)
    static let airway     = rgb(0.99, 0.84, 0.90)
    static let airwayEdge = rgb(0.55, 0.26, 0.40)
    static let carina = CGPoint(x: 0, y: 9.6)

    /// Her right lung (on the bar's left), full: three lobes, a little bigger.
    static func rightLungPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: -5.4, y: 7.0))
        p.curve(to: NSPoint(x: -13.6, y: 1.9), controlPoint1: NSPoint(x: -5.4, y: 3.4), controlPoint2: NSPoint(x: -9.4, y: 1.9))
        p.curve(to: NSPoint(x: -30.2, y: 16.5), controlPoint1: NSPoint(x: -20.2, y: 1.9), controlPoint2: NSPoint(x: -29.4, y: 8.4))
        p.curve(to: NSPoint(x: -31.6, y: 27.7), controlPoint1: NSPoint(x: -30.9, y: 21.8), controlPoint2: NSPoint(x: -31.8, y: 25.4))
        p.curve(to: NSPoint(x: -6.6, y: 25.9), controlPoint1: NSPoint(x: -24.4, y: 23.4), controlPoint2: NSPoint(x: -12.8, y: 22.6))
        p.curve(to: NSPoint(x: -5.4, y: 7.0), controlPoint1: NSPoint(x: -4.6, y: 21.0), controlPoint2: NSPoint(x: -4.4, y: 11.0))
        p.close()
        return p
    }

    /// Her left lung (on the bar's right), full: two lobes, a little smaller, the cardiac notch with the lingula under it.
    static func leftLungPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 5.4, y: 7.0))
        p.curve(to: NSPoint(x: 13.0, y: 2.4), controlPoint1: NSPoint(x: 5.4, y: 3.8), controlPoint2: NSPoint(x: 9.0, y: 2.4))
        p.curve(to: NSPoint(x: 28.6, y: 16.6), controlPoint1: NSPoint(x: 19.0, y: 2.4), controlPoint2: NSPoint(x: 27.8, y: 8.6))
        p.curve(to: NSPoint(x: 30.0, y: 27.4), controlPoint1: NSPoint(x: 29.3, y: 21.8), controlPoint2: NSPoint(x: 30.2, y: 25.2))
        p.curve(to: NSPoint(x: 8.6, y: 26.3), controlPoint1: NSPoint(x: 23.0, y: 23.6), controlPoint2: NSPoint(x: 13.4, y: 23.2))
        // the lingula, then the cardiac notch where the heart sits
        p.curve(to: NSPoint(x: 12.6, y: 19.6), controlPoint1: NSPoint(x: 6.0, y: 25.6), controlPoint2: NSPoint(x: 8.2, y: 20.6))
        p.curve(to: NSPoint(x: 6.0, y: 12.6), controlPoint1: NSPoint(x: 13.6, y: 16.6), controlPoint2: NSPoint(x: 8.4, y: 13.4))
        p.curve(to: NSPoint(x: 5.4, y: 7.0), controlPoint1: NSPoint(x: 5.4, y: 11.0), controlPoint2: NSPoint(x: 5.4, y: 9.0))
        p.close()
        return p
    }

    /// Where each lung is held still as it fills: the top of its inner edge (it grows out sideways and down, as the
    /// ribs swing out and the diaphragm drops).
    static func lungAnchor(_ side: CGFloat) -> CGPoint { CGPoint(x: side * 5.4, y: 2.0) }
    static func lungScale(_ v: CGFloat) -> (x: CGFloat, y: CGFloat) { (0.76 + 0.24 * v, 0.86 + 0.14 * v) }

    /// A point of a full lung (side -1: her right, on the bar's left) where it is at volume v.
    static func lungPoint(_ q: CGPoint, side: CGFloat, volume v: CGFloat) -> CGPoint {
        let a = lungAnchor(side), s = lungScale(v)
        return CGPoint(x: a.x + (q.x - a.x) * s.x, y: a.y + (q.y - a.y) * s.y)
    }

    /// The hilum, where each main bronchus goes in: her right one shorter, wider and steeper (where an inhaled
    /// peanut goes), her left one longer and flatter (it passes under the aortic arch).
    static func hilum(_ side: CGFloat) -> CGPoint { side < 0 ? CGPoint(x: -8.6, y: 15.0) : CGPoint(x: 11.6, y: 13.6) }

    private static func drawLungs(_ m: BreathMoment, at cx: CGFloat, dim: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let v = m.volume
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: cx, y: 0)
        if dim < 1 { g.setAlpha(dim); g.beginTransparencyLayer(auxiliaryInfo: nil) }
        defer { if dim < 1 { g.endTransparencyLayer() } }

        for side in [-1.0, 1.0] as [CGFloat] {
            let a = lungAnchor(side), s = lungScale(v)
            g.saveGState()
            g.translateBy(x: a.x, y: a.y); g.scaleBy(x: s.x, y: s.y); g.translateBy(x: -a.x, y: -a.y)
            drawLung(side: side, m: m)
            g.restoreGState()
        }
        drawAirways(m)
        // a little face on each upper lobe: eyes closed while she breathes, happy once she is done
        for side in [-1.0, 1.0] as [CGFloat] {
            let eye = lungPoint(CGPoint(x: side * 17.5, y: 11.2), side: side, volume: v)
            let cheek = lungPoint(CGPoint(x: side * 19.5, y: 14.4), side: side, volume: v)
            rgb(1.0, 0.46, 0.64, 0.38 + 0.2 * v).setFill()
            NSBezierPath(ovalIn: NSRect(x: cheek.x - 2.2, y: cheek.y - 1.0, width: 4.4, height: 2.0)).fill()
            closedEye(at: eye, happy: m.state == .done, width: 4.2)
        }
    }

    /// One lung in its full shape (the caller scales it to the volume).
    private static func drawLung(side: CGFloat, m: BreathMoment) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let v = m.volume
        let p = side < 0 ? rightLungPath() : leftLungPath()
        p.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.20).setStroke(); p.lineWidth = 2.6; p.stroke()
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        // pink, a touch rosier as it fills
        let top = lungTop.blended(withFraction: 0.12 * v, of: rgb(1.0, 0.70, 0.82)) ?? lungTop
        let bottom = lungBottom.blended(withFraction: 0.15 * v, of: rgb(1.0, 0.42, 0.64)) ?? lungBottom
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: 2), end: CGPoint(x: 0, y: 28), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // the fresh air inside: a glow from the hilum as it fills
        if v > 0.01 {
            let h = hilum(side)
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [NSColor.white.withAlphaComponent(0.42 * v).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1])!
            g.drawRadialGradient(glow, startCenter: h, startRadius: 0, endCenter: h, endRadius: 10 + 12 * v, options: [])
        }
        // the bronchial tree, branching out from the hilum
        let h = hilum(side)
        let tree = NSBezierPath()
        let twigs: [(CGPoint, CGPoint, CGPoint)] = side < 0
            ? [(CGPoint(x: -12.5, y: 9.5), CGPoint(x: -15.5, y: 5.6), CGPoint(x: -11.0, y: 5.0)),
               (CGPoint(x: -19.0, y: 13.0), CGPoint(x: -25.0, y: 10.4), CGPoint(x: -24.5, y: 15.8)),
               (CGPoint(x: -15.0, y: 20.0), CGPoint(x: -21.0, y: 23.0), CGPoint(x: -12.0, y: 22.8)),
               (CGPoint(x: -21.5, y: 19.0), CGPoint(x: -27.0, y: 23.8), CGPoint(x: -25.0, y: 19.0))]
            : [(CGPoint(x: 15.0, y: 9.0), CGPoint(x: 17.0, y: 5.4), CGPoint(x: 13.0, y: 5.2)),
               (CGPoint(x: 20.0, y: 12.6), CGPoint(x: 25.0, y: 10.2), CGPoint(x: 24.2, y: 15.6)),
               (CGPoint(x: 17.5, y: 19.0), CGPoint(x: 21.5, y: 23.2), CGPoint(x: 14.5, y: 22.6)),
               (CGPoint(x: 22.5, y: 18.6), CGPoint(x: 26.6, y: 23.4), CGPoint(x: 26.0, y: 19.4))]
        for (mid, a, b) in twigs {
            tree.move(to: h); tree.line(to: mid)
            tree.move(to: mid); tree.line(to: a)
            tree.move(to: mid); tree.line(to: b)
        }
        tree.lineCapStyle = .round; tree.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.20 + 0.18 * v).setStroke(); tree.lineWidth = 0.8; tree.stroke()
        // the fissures: her right lung's horizontal and oblique ones (three lobes), her left lung's oblique one (two)
        let fissures = NSBezierPath()
        if side < 0 {
            fissures.move(to: NSPoint(x: -30.0, y: 15.4))
            fissures.curve(to: NSPoint(x: -12.6, y: 24.4), controlPoint1: NSPoint(x: -24.0, y: 18.0), controlPoint2: NSPoint(x: -17.0, y: 20.6))
            fissures.move(to: NSPoint(x: -26.4, y: 16.6))
            fissures.curve(to: NSPoint(x: -6.0, y: 15.2), controlPoint1: NSPoint(x: -20.0, y: 15.2), controlPoint2: NSPoint(x: -12.0, y: 15.6))
        } else {
            fissures.move(to: NSPoint(x: 28.6, y: 14.6))
            fissures.curve(to: NSPoint(x: 12.2, y: 24.6), controlPoint1: NSPoint(x: 22.0, y: 17.0), controlPoint2: NSPoint(x: 16.0, y: 20.4))
        }
        lungEdge.withAlphaComponent(0.42).setStroke(); fissures.lineWidth = 0.7; fissures.lineCapStyle = .round; fissures.stroke()
        // a soft shine on the upper outer curve
        NSColor.white.withAlphaComponent(0.5).setFill()
        let shine = NSBezierPath(ovalIn: NSRect(x: side < 0 ? -25.6 : 20.4, y: 6.0, width: 5.2, height: 2.0))
        let gs = NSGraphicsContext.current!.cgContext
        gs.saveGState()
        let sc = CGPoint(x: side < 0 ? -23.0 : 23.0, y: 7.0)
        gs.translateBy(x: sc.x, y: sc.y); gs.rotate(by: side * 0.62); gs.translateBy(x: -sc.x, y: -sc.y)
        shine.fill()
        gs.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
        lungEdge.withAlphaComponent(0.85).setStroke(); p.lineWidth = 0.8; p.stroke()
    }

    /// The trachea down from the top edge, the carina and the two main bronchi, with the air travelling through them:
    /// soft glows that move with the breath itself (in on the in-breath, out on the out-breath), fastest in the middle
    /// of a breath and still at the turns and in the holds.
    private static func drawAirways(_ m: BreathMoment) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let v = m.volume
        let ends = [lungPoint(hilum(-1), side: -1, volume: v), lungPoint(hilum(1), side: 1, volume: v)]
        func bronchus(_ e: CGPoint) -> NSBezierPath {
            let b = NSBezierPath()
            b.move(to: carina)
            b.curve(to: e, controlPoint1: NSPoint(x: carina.x + (e.x - carina.x) * 0.25, y: carina.y + 1.6),
                    controlPoint2: NSPoint(x: carina.x + (e.x - carina.x) * 0.7, y: e.y - (e.y - carina.y) * 0.3))
            return b
        }
        let trachea = NSBezierPath()
        trachea.move(to: NSPoint(x: 0, y: -1)); trachea.line(to: carina)
        let pipes: [(NSBezierPath, CGFloat)] = [(trachea, 3.4), (bronchus(ends[0]), 2.7), (bronchus(ends[1]), 2.2)]
        for (pass, (color, extra)) in [(NSColor.white.withAlphaComponent(0.16), 2.8), (airwayEdge, 1.4), (airway, 0)].enumerated() {
            for (p, w) in pipes {
                p.lineCapStyle = .round; p.lineJoinStyle = .round
                color.setStroke(); p.lineWidth = w + extra; p.stroke()
            }
            _ = pass
        }
        // the cartilage rings
        airwayEdge.withAlphaComponent(0.55).setStroke()
        for y in [1.0, 3.2, 5.4, 7.6] as [CGFloat] {
            let ring = NSBezierPath()
            ring.move(to: NSPoint(x: -1.5, y: y)); ring.curve(to: NSPoint(x: 1.5, y: y), controlPoint1: NSPoint(x: -0.8, y: y + 0.7), controlPoint2: NSPoint(x: 0.8, y: y + 0.7))
            ring.lineWidth = 0.6; ring.stroke()
        }
        // the air: three glows spaced along the airway, moving with the volume itself
        guard m.flow > 0.01 else { return }
        let inward = m.step == .inhale
        let tint = inward ? aqua : ember
        let core = tint.blended(withFraction: 0.3, of: .white) ?? tint
        g.saveGState()
        for k in 0..<3 {
            var p = (v * 1.6 + CGFloat(k) / 3).truncatingRemainder(dividingBy: 1)
            if p < 0 { p += 1 }
            let alpha = m.flow * sin(.pi * p) * 0.95
            guard alpha > 0.02 else { continue }
            var spots: [(CGPoint, CGFloat)] = []
            if p < 0.6 {
                spots.append((CGPoint(x: 0, y: -2 + (carina.y + 2) * p / 0.6), 6.0))
            } else {
                let q = (p - 0.6) / 0.4
                for e in ends { spots.append((CGPoint(x: carina.x + (e.x - carina.x) * q, y: carina.y + (e.y - carina.y) * q), 4.8)) }
            }
            for (c, r) in spots {
                let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [core.withAlphaComponent(alpha).cgColor, tint.withAlphaComponent(alpha * 0.6).cgColor,
                                               tint.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.4, 1])!
                g.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
            }
        }
        g.restoreGState()
    }

    /// A closed eye: a soft "u" (relaxed), or "^" once she is done.
    private static func closedEye(at c: CGPoint, happy: Bool, width w: CGFloat) {
        let p = NSBezierPath()
        if happy {
            p.move(to: NSPoint(x: c.x - w / 2, y: c.y + 0.9))
            p.curve(to: NSPoint(x: c.x + w / 2, y: c.y + 0.9), controlPoint1: NSPoint(x: c.x - w / 4, y: c.y - 1.5), controlPoint2: NSPoint(x: c.x + w / 4, y: c.y - 1.5))
        } else {
            p.move(to: NSPoint(x: c.x - w / 2, y: c.y - 0.6))
            p.curve(to: NSPoint(x: c.x + w / 2, y: c.y - 0.6), controlPoint1: NSPoint(x: c.x - w / 4, y: c.y + 1.7), controlPoint2: NSPoint(x: c.x + w / 4, y: c.y + 1.7))
        }
        p.lineWidth = 1.1; p.lineCapStyle = .round
        MascotArt.ink.setStroke(); p.stroke()
    }

    // MARK: The guide: what to do, the count, and the round's map under it

    static func guideLine(_ m: BreathMoment) -> (word: String, count: String?, color: NSColor, sub: String?) {
        switch m.state {
        case .ready:
            return (leadInLine, nil, .white, nil)
        case .paused:
            return (pausedLine, nil, mist, "tap to go on")
        case .done:
            return (niceLine, nil, peach.blended(withFraction: 0.35, of: .white) ?? peach, "tap for \(BreathCoach.rounds) more")
        case .breathing:
            guard let s = m.step else {
                let line = m.reason == .pattern ? m.pattern.title : (m.reason == .again ? againLine : leadInLine)
                return (line, nil, .white, nil)
            }
            return (s.word, "\(m.count)", color(s), nil)
        }
    }

    private static func drawGuide(_ m: BreathMoment, _ L: BreathLayout) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let line = guideLine(m)
        let x = L.guide.minX
        let wordColor = line.color.blended(withFraction: 0.45, of: .white) ?? line.color
        let wa: [NSAttributedString.Key: Any] = [.font: wordFont, .foregroundColor: line.count == nil ? line.color : wordColor]
        let ws = (line.word as NSString).size(withAttributes: wa)
        (line.word as NSString).draw(at: NSPoint(x: x, y: 11 - ws.height / 2), withAttributes: wa)
        if let c = line.count {
            // the count pops a little each time it ticks
            let age = m.countAge
            let pop: CGFloat = age < 0.35 ? 1 + 0.16 * (1 - CGFloat(age / 0.35)) * (1 - CGFloat(age / 0.35)) : 1
            let ca: [NSAttributedString.Key: Any] = [.font: countFont, .foregroundColor: line.color]
            let cs = (c as NSString).size(withAttributes: ca)
            let cx = x + ws.width + 5 + cs.width / 2, cy: CGFloat = 11
            g.saveGState()
            g.translateBy(x: cx, y: cy); g.scaleBy(x: pop, y: pop); g.translateBy(x: -cx, y: -cy)
            (c as NSString).draw(at: NSPoint(x: cx - cs.width / 2, y: cy - cs.height / 2), withAttributes: ca)
            g.restoreGState()
        }
        if let sub = line.sub {
            (sub as NSString).draw(at: NSPoint(x: x, y: 19.6), withAttributes: [.font: smallFont, .foregroundColor: NSColor.white.withAlphaComponent(0.5)])
        } else {
            drawMap(m, x: x, width: L.guide.width - 2)
        }
    }

    /// The round as a line under the guide: one segment per phase, as long as the phase (4-7-8 reads 4 : 7 : 8),
    /// lit up to where she is, with a dot at "now".
    private static func drawMap(_ m: BreathMoment, x x0: CGFloat, width w: CGFloat) {
        let y: CGFloat = 24.2
        let gap: CGFloat = 2.2
        let phases = m.pattern.phases
        let usable = w - gap * CGFloat(phases.count - 1)
        var x = x0
        var dot: CGPoint?
        let started = m.step != nil
        for (i, ph) in phases.enumerated() {
            let sw = usable * CGFloat(ph.length / m.pattern.cycle)
            let c = color(ph.step)
            let track = NSBezierPath(roundedRect: NSRect(x: x, y: y - 1.1, width: sw, height: 2.2), xRadius: 1.1, yRadius: 1.1)
            c.withAlphaComponent(0.22).setFill(); track.fill()
            var lit: CGFloat = 0
            if started {
                if i < m.phaseIndex { lit = 1 } else if i == m.phaseIndex { lit = CGFloat(m.phaseElapsed / ph.length) }
            }
            if lit > 0 {
                let f = NSBezierPath(roundedRect: NSRect(x: x, y: y - 1.1, width: max(2.2, sw * lit), height: 2.2), xRadius: 1.1, yRadius: 1.1)
                c.withAlphaComponent(0.9).setFill(); f.fill()
                if i == m.phaseIndex { dot = CGPoint(x: x + sw * lit, y: y) }
            }
            x += sw + gap
        }
        let d = dot ?? CGPoint(x: x0, y: y)
        let dc = color(m.step)
        dc.withAlphaComponent(0.3).setFill()
        NSBezierPath(ovalIn: NSRect(x: d.x - 3.4, y: d.y - 3.4, width: 6.8, height: 6.8)).fill()
        NSColor.white.withAlphaComponent(started ? 0.95 : 0.6).setFill()
        NSBezierPath(ovalIn: NSRect(x: d.x - 1.9, y: d.y - 1.9, width: 3.8, height: 3.8)).fill()
    }

    // MARK: The rounds: one dot each

    private static func drawDots(_ m: BreathMoment, _ L: BreathLayout) {
        let done = m.state == .done
        for i in 0..<BreathCoach.rounds {
            let c = CGPoint(x: L.dots.minX + 3 + CGFloat(i) * dotGap, y: 15)
            let filled = i < m.roundsDone
            let current = !done && i == m.roundsDone && m.step != nil
            if done {
                pink.withAlphaComponent(0.28).setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x - 4.6, y: c.y - 4.6, width: 9.2, height: 9.2)).fill()
            }
            if filled {
                pink.setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x - 2.7, y: c.y - 2.7, width: 5.4, height: 5.4)).fill()
            } else if current {
                let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 2.4, y: c.y - 2.4, width: 4.8, height: 4.8))
                pink.setStroke(); ring.lineWidth = 1.1; ring.stroke()
                let k = CGFloat(m.cyclePosition)
                pink.withAlphaComponent(0.85).setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x - 1.4 * k, y: c.y - 1.4 * k, width: 2.8 * k, height: 2.8 * k)).fill()
            } else {
                let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 2.4, y: c.y - 2.4, width: 4.8, height: 4.8))
                NSColor.white.withAlphaComponent(0.28).setStroke(); ring.lineWidth = 1; ring.stroke()
            }
        }
    }

    // MARK: The rhythm's chip (a tap: the next one)

    private static func drawChip(_ p: BreathPattern, _ L: BreathLayout) {
        let r = L.chip
        let pill = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        rgb(0.16, 0.10, 0.27).setFill(); pill.fill()
        lavender.withAlphaComponent(0.55).setStroke()
        let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: r.height / 2 - 0.5, yRadius: r.height / 2 - 0.5)
        rim.lineWidth = 1; rim.stroke()
        // a little clockwise arrow on the left (like ↻): "the next one"
        let c = CGPoint(x: r.minX + 12.5, y: r.midY + 0.2), rad: CGFloat = 3.7
        func on(_ deg: CGFloat) -> CGPoint { CGPoint(x: c.x + rad * cos(deg * .pi / 180), y: c.y + rad * sin(deg * .pi / 180)) }
        let loop = NSBezierPath()
        loop.move(to: on(-40))
        for d in stride(from: -40.0, through: 235.0, by: 5.0) { loop.line(to: on(CGFloat(d))) }    // y grows down: clockwise
        loop.lineWidth = 1.3; loop.lineCapStyle = .round; loop.lineJoinStyle = .round
        lavender.setStroke(); loop.stroke()
        let th: CGFloat = 235 * .pi / 180
        let dir = CGPoint(x: -sin(th), y: cos(th)), nrm = CGPoint(x: -dir.y, y: dir.x)
        let end = on(235)
        let tip = CGPoint(x: end.x + dir.x * 1.6, y: end.y + dir.y * 1.6)
        let head = NSBezierPath()
        head.move(to: tip)
        head.line(to: CGPoint(x: end.x - dir.x * 0.9 + nrm.x * 2.1, y: end.y - dir.y * 0.9 + nrm.y * 2.1))
        head.line(to: CGPoint(x: end.x - dir.x * 0.9 - nrm.x * 2.1, y: end.y - dir.y * 0.9 - nrm.y * 2.1))
        head.close()
        lavender.setFill(); head.fill()
        let a: [NSAttributedString.Key: Any] = [.font: chipFont, .foregroundColor: NSColor.white.withAlphaComponent(0.93)]
        let s = (p.chip as NSString).size(withAttributes: a)
        let tx = r.minX + 21 + (r.width - 21 - 6 - s.width) / 2
        (p.chip as NSString).draw(at: NSPoint(x: tx, y: r.midY - s.height / 2), withAttributes: a)
    }

    // MARK: The mug on its cushion

    static let cushionTop = rgb(0.62, 0.52, 0.92)
    static let cushionBottom = rgb(0.40, 0.30, 0.72)

    static func mugPose(_ m: BreathMoment) -> (pose: MascotPose, sparkles: CGFloat?) {
        var pose = MascotPose()
        pose.outfit = Wardrobe.current
        pose.headphones = Wardrobe.headphones
        var sparkles: CGFloat?
        switch m.state {
        case .ready, .paused:
            pose.look = 0.8                                  // eyes open, toward the guide
        case .breathing:
            if m.step == nil {
                pose.look = 0.8
            } else {
                pose.blink = 1                               // eyes closed, breathing along
                pose.squash = 0.08 - 0.16 * m.volume
                pose.lift = 0.7 * m.volume
            }
        case .done:
            pose.mood = .happy
            let age = m.doneAge ?? 10
            if age < 0.9 { sparkles = CGFloat(age) }
            let u = CGFloat(min(1, age / 0.8))
            pose.squash = 0.1 * u                            // it sinks into the cushion, relaxed
        }
        return (pose, sparkles)
    }

    static let mugHeight: CGFloat = 17
    static func mugFeet(_ L: BreathLayout) -> CGPoint { CGPoint(x: L.mugX, y: 25.4) }

    private static func drawMug(_ m: BreathMoment, _ L: BreathLayout) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let feet = mugFeet(L)
        // the cushion (a zafu): she sits on it, cross-legged as a mug can be
        let cushion = NSBezierPath(roundedRect: NSRect(x: feet.x - 13, y: 23.6, width: 26, height: 5.6), xRadius: 2.8, yRadius: 2.8)
        NSColor.white.withAlphaComponent(0.16).setStroke(); cushion.lineWidth = 1.6; cushion.stroke()
        NSGraphicsContext.saveGraphicsState()
        cushion.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [cushionTop.cgColor, cushionBottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: 23.6), end: CGPoint(x: 0, y: 29.2), options: [])
        NSColor.white.withAlphaComponent(0.28).setFill()
        NSBezierPath(roundedRect: NSRect(x: feet.x - 9, y: 24.4, width: 18, height: 1.0), xRadius: 0.5, yRadius: 0.5).fill()
        NSGraphicsContext.restoreGraphicsState()
        rgb(0.20, 0.12, 0.40).setStroke(); cushion.lineWidth = 0.6; cushion.stroke()
        let (pose, sparkles) = mugPose(m)
        MascotArt.draw(pose, feet: feet, height: mugHeight)
        if let s = sparkles { MascotArt.drawSparkles(age: s, feet: feet) }
    }
}

// MARK: - The view

/// The coach on the bar. An NSButton (a plain NSView never gets Touch Bar taps); a tap arrives on the RELEASE, in the
/// button's action, and its x comes from the current event. Built with `BreatheView()` and nothing else.
final class BreatheView: NSButton, BarGame {

    static let preferredWidth: CGFloat = 988
    static let fps: Double = 60
    /// Where her rhythm is kept (the preview swaps in its own store).
    static var defaults: UserDefaults = .standard
    static let patternKey = "breathe.pattern"

    private(set) var coach = BreathCoach()

    /// The ‹ (the first 28 pt) was tapped.
    var onExit: (() -> Void)?
    /// Every tap (the bar's idle clock).
    var onTouch: (() -> Void)?
    /// A light trackpad tap at every phase change (false = light; the coach never asks for a firm one).
    var onHaptic: ((Bool) -> Void)?
    /// The clock; the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// Transitions only, never per frame.
    var log: (String) -> Void = { Log.write($0) }

    /// Off screen: no timers at all, and breathing time stands still until it is back.
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            let t = now()
            if paused {
                coach.freeze(at: t)
                logStopped()
            } else {
                coach.thaw(at: t)
                if !begun && window != nil { begin() }
            }
            schedule()
            needsDisplay = true
        }
    }

    /// Frames really drawn (the host's proof that it is on the bar).
    private(set) var framesDrawn = 0
    /// A frame clock is running (only while something moves).
    var isTicking: Bool { frameTimer != nil }
    /// The session has started (it does when it lands on the bar, or on a first tap).
    private(set) var begun = false

    private var frameTimer: Timer?
    private var stoppedLogged = true
    private var toldNoPosition = false

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: BreathLayout.height) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    /// The only way the app builds it: `BreatheView()`.
    convenience init() {
        self.init(frame: NSRect(x: 0, y: 0, width: BreatheView.preferredWidth, height: BreathLayout.height))
    }

    private func setUp() {
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        let saved = Self.defaults.string(forKey: Self.patternKey).flatMap(BreathPattern.init(rawValue:))
        coach = BreathCoach(pattern: saved ?? .fourSevenEight)
    }

    deinit { frameTimer?.invalidate() }

    // MARK: On the bar

    /// It starts breathing as soon as it is on the bar (the lead-in gives her a moment).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopTimers(); return }
        if paused { return }
        if !begun { begin() } else { schedule() }
    }

    /// Starts the session: "Get comfy…", then round 1. (The preview calls it directly.)
    func begin() {
        guard !begun else { return }
        begun = true
        handle(coach.begin(at: now()))
        schedule()
        needsDisplay = true
    }

    // MARK: Input

    @objc private func tapped() {
        let e = NSApp.currentEvent
        let x = Self.x(of: e, in: self)
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("breathe: a tap without a position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
        }
        tap(atX: x)
    }

    /// A tap at `x` along the bar: the ‹ leaves, the chip changes the rhythm, anywhere else pauses or resumes
    /// (or, once a set is done, goes on for four more). nil: the bar did not say where (never the ‹).
    func tap(atX x: CGFloat?) {
        onTouch?()
        let L = BreathLayout(width: bounds.width)
        let target = L.target(at: x)
        if target == .back { leave(); return }
        if paused { paused = false }                // a tap means she can see it
        let t = now()
        switch target {
        case .chip:
            let p = coach.pattern.next
            Self.defaults.set(p.rawValue, forKey: Self.patternKey)
            begun = true
            handle(coach.setPattern(p, at: t))
        case .bar, .back:
            if !begun { begun = true; handle(coach.begin(at: t)) } else { handle(coach.tap(at: t)) }
        }
        needsDisplay = true
        schedule()
    }

    private func leave() {
        coach.freeze(at: now())
        logStopped()
        stopTimers()
        needsDisplay = true
        onExit?()
    }

    private func logStopped() {
        guard begun, !stoppedLogged else { return }
        stoppedLogged = true
        log("breathe: stopped after \(coach.totalRounds) round\(coach.totalRounds == 1 ? "" : "s")")
    }

    /// Where the tap landed along the view, from the event that delivered it (the release, on the real bar).
    static func x(of event: NSEvent?, in view: NSView) -> CGFloat? {
        guard let e = event else { return nil }
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard e.window != nil, e.window === view.window else { return nil }
            return view.convert(e.locationInWindow, from: nil).x
        case .directTouch:
            return e.allTouches().first.map { $0.location(in: view).x }
        default:
            return nil
        }
    }

    private func handle(_ events: [BreathCoach.Event]) {
        for ev in events {
            switch ev {
            case .started(let p):
                stoppedLogged = false
                log("breathe: start (\(p.logName))")
            case .phase:
                onHaptic?(false)
            case .round:
                break
            case .done(let n):
                onHaptic?(false)
                log("breathe: nice, \(n) rounds of \(coach.pattern.logName)")
            case .paused:
                log("breathe: paused in round \(coach.round)")
            case .resumed:
                log("breathe: resumed")
            }
        }
    }

    // MARK: Clock: 60 fps only while something moves; nothing while paused

    /// Moves the coach on to now and redraws. The frame timer calls it; so does the preview.
    func tick() {
        guard !paused else { return }
        handle(coach.advance(to: now()))
        needsDisplay = true
        schedule()
    }

    private func schedule() {
        guard !paused, coach.isAnimating(at: now()) else { stopTimers(); return }
        guard frameTimer == nil else { return }
        // .common modes: a default-mode timer freezes while a touch is being tracked
        let tm = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(tm, forMode: .common)
        frameTimer = tm
    }

    private func stopTimers() {
        frameTimer?.invalidate()
        frameTimer = nil
    }

    // MARK: Draw

    /// The bar is TOP-DOWN. Whatever the host does, draw in that space.
    override func draw(_ dirty: NSRect) {
        framesDrawn += 1
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        // the moment the coach was last moved on to: a redraw for any other reason shows the same picture
        BreathArt.draw(coach.moment(at: coach.clock), in: bounds)
    }
}
