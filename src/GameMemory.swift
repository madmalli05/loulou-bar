import Cocoa

// ===========================================================================
// Memory Rounds: Simon Says with organs, on the whole Touch Bar.
//
// Five pads across the bar, each an organ with its own colour: heart (red), lungs (pink), brain (purple),
// bone (cream), eye (cyan). The game lights a sequence, one pad after another (a glow and a little bounce,
// 0.45 s each at first, quicker every round); she repeats it by tapping the pads in order (anywhere in a pad's
// column counts). A right tap flashes the pad; the whole sequence right: "Round N ✓", one more pad is added
// and the WHOLE sequence plays again. A wrong tap: that pad flashes red, the right one shows, game over: the
// rounds she cleared, her best, a NEW BEST sparkle, tap to play again. The mug watches from the right end
// (the attending): it follows the lights, cheers a round, gasps at a mistake. No sound (she may be in a
// library): light and trackpad haptics only.
//
//   MemoryEngine  pure rules and timeline: tap(pad:at:), advance(to:), resume(at:). No clock of its own and an
//                 injectable random source, so the preview plays whole games in virtual time.
//   MemoryBoard   where everything sits for a given width (572...1000 pt), and which pad a tap's x is in.
//   MemoryArt     pure drawing: an engine and a moment in, pixels out.
//   MemoryView    the NSButton on the bar (the whole bar: the host presents it with placement 1).
//
// It costs nothing while she thinks: frames (60 fps) run only while something moves (the playback, a pad's
// flash, the round's cheer, a mistake, the result card coming in). Her turn keeps one one-shot timer (the
// answer timeout) and nothing else; paused (off screen) keeps no timer at all.
// Everything is drawn TOP-DOWN (y grows downward), like every view on the bar.
// ===========================================================================

enum MemoryOrgan: Int, CaseIterable {
    case heart, lungs, brain, bone, eye

    var name: String { ["heart", "lungs", "brain", "bone", "eye"][rawValue] }
    var emoji: String { ["❤️", "🫁", "🧠", "🦴", "👁️"][rawValue] }

    /// The pad's colour.
    var color: NSColor {
        switch self {
        case .heart: return NSColor(srgbRed: 1.00, green: 0.24, blue: 0.30, alpha: 1)
        case .lungs: return NSColor(srgbRed: 1.00, green: 0.50, blue: 0.74, alpha: 1)
        case .brain: return NSColor(srgbRed: 0.66, green: 0.44, blue: 1.00, alpha: 1)
        case .bone:  return NSColor(srgbRed: 1.00, green: 0.87, blue: 0.62, alpha: 1)
        case .eye:   return NSColor(srgbRed: 0.25, green: 0.85, blue: 1.00, alpha: 1)
        }
    }
}

// MARK: - The rules and the timeline

final class MemoryEngine {

    enum Phase: Equatable {
        case title       // the title card: the first tap starts
        case watch       // the sequence plays; her taps are ignored
        case answer      // her turn
        case cleared     // "Round N ✓"; then the sequence grows by one and plays again
        case mistake     // the wrong pad flashes red and the right one shows (or her time ran out)
        case over        // the result card: tap to play again
    }

    enum Event: Equatable {
        case started
        case lit(Int)                                   // a pad lit in the playback
        case yourTurn
        case good(Int)                                  // a right pad, the round goes on
        case cleared(round: Int)                        // the last right pad of a round
        case wrong(pad: Int, expected: Int)
        case timeUp(expected: Int)
        case over(round: Int, cleared: Int, newBest: Bool)
        case ignored                                    // a tap while the game was not listening
    }

    static let pads = MemoryOrgan.allCases.count

    // The timeline, in seconds.
    static let firstLeadIn = 0.75     // a new game (or a resumed one): the pads brighten, "Watch", then the first light
    static let leadIn = 0.5           // after "Round N ✓" (clearedFor), before the first light
    static let clearedFor = 1.0
    static let flashFor = 0.3         // her tap's flash
    static let mistakeFor = 1.9       // the red flash, then the right pad, then the result card
    static let overGuard = 0.6        // a tap this soon after the card appears is a leftover, not "play again"
    static let overSettle = 1.6       // the card's entrance and its sparkles
    static let turnSettle = 0.25      // "Your turn" pops in

    /// How long each pad stays lit, and the dark between two: 0.45 s + 0.22 s in round 1, a little quicker every
    /// round, down to 0.28 s + 0.12 s from round 10 on.
    static func onTime(round r: Int) -> Double { max(0.28, 0.45 - 0.019 * Double(max(r, 1) - 1)) }
    static func gapTime(round r: Int) -> Double { max(0.12, 0.22 - 0.011 * Double(max(r, 1) - 1)) }
    static func period(round r: Int) -> Double { onTime(round: r) + gapTime(round: r) }

    /// Her turn: no tap for this long and the round is lost ("Time's up"). The only timer while she thinks.
    var answerTimeout: Double = 20
    var random: () -> Double
    /// A new best ROUND REACHED (the round she was playing when a game ended), the moment it is beaten, so leaving
    /// mid-game keeps it. Clearing round N reaches round N + 1.
    var onBest: ((Int) -> Void)?

    private(set) var phase: Phase = .title
    private(set) var sequence: [Int] = []
    private(set) var entered = 0               // right taps so far this round
    private(set) var cleared = 0               // rounds cleared this game
    private(set) var best: Int                 // the best round reached (UserDefaults "game.memory.best")
    private(set) var newBest = false           // this game went past the best
    private(set) var bestAtStart = 0           // the best when this game began (the banner says "new best!" once)
    private(set) var phaseAt: Double = 0       // when the phase began
    private(set) var playAt: Double = 0        // when the playback's first pad lights
    private(set) var lastInputAt: Double = 0   // her last tap, or the start of her turn: the timeout counts from it
    private(set) var flash: (pad: Int, at: Double)?
    private(set) var wrongPad: Int?            // nil when her time ran out
    private(set) var expectedPad: Int?
    private(set) var timedOut = false
    private(set) var clock: Double = 0         // the moment it has been advanced to

    init(best: Int = 0, random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.best = best
        self.random = random
    }

    var round: Int { sequence.count }
    /// From the first tap until the result card: the host should not put anything over the bar meanwhile.
    var inGame: Bool { phase != .title && phase != .over }

    // MARK: The playback

    /// When step `i` of the playback lights.
    func lightTime(_ i: Int) -> Double { playAt + Double(i) * Self.period(round: round) }
    var playbackEnd: Double { lightTime(max(round, 1) - 1) + Self.onTime(round: round) }

    /// The playback at `t`: which step is lit (its index in the sequence, the pad), for how long it has been lit,
    /// and how bright (a quick fade in, a softer fade out). nil between two lights.
    func playbackLight(at t: Double) -> (step: Int, pad: Int, age: Double, level: CGFloat)? {
        guard phase == .watch, round > 0, t >= playAt else { return nil }
        let i = Int((t - playAt) / Self.period(round: round))
        guard i < round else { return nil }
        let from = lightTime(i), to = from + Self.onTime(round: round)
        guard t < to else { return nil }
        let level = min(1, (t - from) / 0.05, (to - t) / 0.1)
        return (i, sequence[i], max(0, t - from), CGFloat(max(0, level)))
    }

    // MARK: Time

    /// Moves the timeline on to `t`: the playback's lights, her turn, the time-out, the next round, the result.
    @discardableResult
    func advance(to t: Double) -> [Event] {
        guard t > clock else { return [] }
        let old = clock
        clock = t
        var events: [Event] = []
        var moved = true
        while moved {
            moved = false
            switch phase {
            case .title, .over:
                break
            case .watch:
                for i in 0..<round where lightTime(i) > old && lightTime(i) <= t { events.append(.lit(sequence[i])) }
                let end = playbackEnd
                if t >= end {
                    phase = .answer; phaseAt = end; lastInputAt = end
                    events.append(.yourTurn)
                    moved = true
                }
            case .answer:
                let due = lastInputAt + answerTimeout
                if t >= due {
                    timedOut = true; wrongPad = nil; expectedPad = sequence[entered]; flash = nil
                    phase = .mistake; phaseAt = due
                    events.append(.timeUp(expected: sequence[entered]))
                    moved = true
                }
            case .cleared:
                let due = phaseAt + Self.clearedFor
                if t >= due {
                    beginRound(at: due, leadIn: Self.leadIn, grow: true)
                    moved = true
                }
            case .mistake:
                let due = phaseAt + Self.mistakeFor
                if t >= due {
                    phase = .over; phaseAt = due
                    events.append(.over(round: round, cleared: cleared, newBest: newBest))
                    moved = true
                }
            }
        }
        return events
    }

    /// Is anything moving at `t`? (The view runs frames only then.)
    func isAnimating(at t: Double) -> Bool {
        switch phase {
        case .title: return false
        case .watch, .cleared, .mistake: return true
        case .answer:
            if let f = flash, t < f.at + Self.flashFor { return true }
            return t < phaseAt + Self.turnSettle
        case .over: return t < phaseAt + Self.overSettle
        }
    }

    /// The next moment something will happen by itself while nothing moves: her answer's time-out. nil: never.
    func nextWake() -> Double? { phase == .answer ? lastInputAt + answerTimeout : nil }

    // MARK: Input

    /// A tap on `pad` (nil: not on a pad) at `t`. From the title or the result card it starts a game; in her turn
    /// it answers; while the sequence plays, the round cheers or a mistake shows, it is ignored.
    func tap(pad: Int?, at t: Double) -> [Event] {
        var events = advance(to: t)
        switch phase {
        case .title:
            events += start(at: t)
        case .over:
            events += t - phaseAt >= Self.overGuard ? start(at: t) : [.ignored]
        case .watch, .cleared, .mistake:
            events.append(.ignored)
        case .answer:
            guard let p = pad, (0..<Self.pads).contains(p) else { events.append(.ignored); break }
            lastInputAt = t
            let want = sequence[entered]
            guard p == want else {
                wrongPad = p; expectedPad = want; flash = nil
                phase = .mistake; phaseAt = t
                events.append(.wrong(pad: p, expected: want))
                break
            }
            entered += 1
            flash = (p, t)
            guard entered == round else { events.append(.good(p)); break }
            cleared = round
            if round + 1 > best { best = round + 1; newBest = true; onBest?(best) }     // she has reached the next round
            phase = .cleared; phaseAt = t
            events.append(.cleared(round: round))
        }
        return events
    }

    /// Back on screen after a pause: her round is kept and its whole sequence plays again from the start (a long
    /// pause would have used up her turn, and nobody remembers a sequence shown minutes ago).
    @discardableResult
    func resume(at t: Double) -> [Event] {
        clock = max(clock, t)
        switch phase {
        case .title, .over:
            return []
        case .watch, .answer:
            beginRound(at: t, leadIn: Self.firstLeadIn, grow: false)
        case .cleared:
            beginRound(at: t, leadIn: Self.firstLeadIn, grow: true)
        case .mistake:
            phase = .over; phaseAt = t
            return [.over(round: round, cleared: cleared, newBest: newBest)]
        }
        return []
    }

    /// Back to the title (she left with the back button). The best is kept.
    func reset() {
        phase = .title
        sequence = []; entered = 0; cleared = 0
        flash = nil; wrongPad = nil; expectedPad = nil; timedOut = false; newBest = false
    }

    private func start(at t: Double) -> [Event] {
        bestAtStart = best
        sequence = []
        cleared = 0; newBest = false; timedOut = false; wrongPad = nil; expectedPad = nil
        beginRound(at: t, leadIn: Self.firstLeadIn, grow: true)
        if best < 1 { best = 1; onBest?(1) }      // reaching round 1 counts, but is no record to celebrate
        clock = max(clock, t)
        return [.started]
    }

    private func beginRound(at t: Double, leadIn: Double, grow: Bool) {
        if grow { sequence.append(nextPad()) }
        entered = 0; flash = nil
        phase = .watch; phaseAt = t; playAt = t + leadIn
    }

    private func nextPad() -> Int { min(Self.pads - 1, max(0, Int(random() * Double(Self.pads)))) }
}

// MARK: - Where things sit

/// The bar from left to right: the back button (28 pt), the status (whose turn, the round), the five pads, the mug.
struct MemoryBoard {
    static let backWidth: CGFloat = 28
    static let height: CGFloat = 30

    let width: CGFloat
    let status: NSRect
    let field: NSRect          // the five pads, 2 pt from the top and the bottom
    let gap: CGFloat
    let padWidth: CGFloat
    let mugX: CGFloat          // where the attending stands (its feet)

    init(width w: CGFloat) {
        width = w
        status = NSRect(x: Self.backWidth + 6, y: 0, width: w >= 760 ? 92 : 80, height: Self.height)
        mugX = (w - 18).rounded()
        let x0 = status.maxX + 4, x1 = w - 40
        gap = max(5, min(10, ((x1 - x0) * 0.012).rounded()))
        field = NSRect(x: x0, y: 2, width: max(0, x1 - x0), height: Self.height - 4)
        padWidth = max(0, (field.width - 4 * gap) / CGFloat(MemoryEngine.pads))
    }

    func pad(_ i: Int) -> NSRect {
        NSRect(x: field.minX + CGFloat(i) * (padWidth + gap), y: field.minY, width: padWidth, height: field.height)
    }

    /// Which pad's column a tap at `x` is in: the columns meet in the middle of each gap and the outer two reach a
    /// few points past the field. The back button, the status and the mug are no pad (nil): a tap there is ignored.
    func pad(at x: CGFloat) -> Int? {
        let reach: CGFloat = 4
        guard padWidth > 0, x >= field.minX - reach, x < field.maxX + reach else { return nil }
        let i = Int(((x - field.minX + gap / 2) / (padWidth + gap)).rounded(.down))
        return min(max(i, 0), MemoryEngine.pads - 1)
    }

    func isBack(_ x: CGFloat) -> Bool { x < Self.backWidth }
}

// MARK: - The drawing

enum MemoryArt {

    enum Face { case calm, sing, shocked }
    /// The organs as drawn icons (with faces), or as Apple's emoji (the harness compares them at real size).
    enum IconStyle { case drawn, emoji }
    static var iconStyle: IconStyle = .drawn

    /// The organs' nominal height on a pad.
    static let iconSize: CGFloat = 19

    static let cyanText = NSColor(srgbRed: 0.55, green: 0.90, blue: 1.00, alpha: 1)
    static let green    = NSColor(srgbRed: 0.40, green: 0.95, blue: 0.55, alpha: 1)
    static let red      = NSColor(srgbRed: 1.00, green: 0.22, blue: 0.27, alpha: 1)
    static let gold     = NSColor(srgbRed: 1.00, green: 0.84, blue: 0.32, alpha: 1)
    static let lavender = NSColor(srgbRed: 0.80, green: 0.70, blue: 1.00, alpha: 1)

    static func draw(_ e: MemoryEngine, at t: Double, in b: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let board = MemoryBoard(width: b.width)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: b.minX, y: b.minY)
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: b.width, height: b.height)).addClip()

        drawBackground(width: b.width, height: b.height)
        let looks = (0..<MemoryEngine.pads).map { padLook(e, $0, at: t) }
        let base = fieldLight(e, at: t)
        // the title and result cards sit over the middle pads: an organ the card would cut in half is left out
        let card = cardLines(e).map { cardFrame($0.top, $0.bottom, board: board).rect.insetBy(dx: -2, dy: 0) }
        for i in looks.indices where looks[i].level > 0.01 || looks[i].red > 0.01 { drawSpill(board.pad(i), looks[i], i) }
        for i in looks.indices {
            let r = board.pad(i)
            let covered = card.map { $0.intersects(NSRect(x: r.midX - 12, y: 0, width: 24, height: 30)) } ?? false
            drawPad(i, looks[i], board: board, dim: base + (1 - base) * max(looks[i].level, looks[i].red), icon: !covered)
        }
        drawStatus(e, at: t, board: board)
        drawBack()
        drawCard(e, at: t, board: board)
        drawAttending(e, at: t, board: board)
    }

    // MARK: Background and the back button

    private static func drawBackground(width w: CGFloat, height h: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        // the club's deep purple wall, as in the disco
        let wall = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [NSColor(srgbRed: 0.05, green: 0.01, blue: 0.10, alpha: 1).cgColor,
                                       NSColor(srgbRed: 0.12, green: 0.03, blue: 0.19, alpha: 1).cgColor] as CFArray,
                              locations: [0, 1])!
        g.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsAfterEndLocation])
    }

    /// The first 28 pt: a "‹" in a rounded dark pill.
    private static func drawBack() {
        let pill = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 3, width: 22, height: 24), xRadius: 7, yRadius: 7)
        NSColor(white: 0.19, alpha: 1).setFill(); pill.fill()
        NSColor.white.withAlphaComponent(0.14).setStroke(); pill.lineWidth = 0.8; pill.stroke()
        let chevron = NSBezierPath()
        chevron.move(to: NSPoint(x: 15.6, y: 9.6)); chevron.line(to: NSPoint(x: 10.4, y: 15)); chevron.line(to: NSPoint(x: 15.6, y: 20.4))
        chevron.lineWidth = 2.2; chevron.lineCapStyle = .round; chevron.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.92).setStroke(); chevron.stroke()
    }

    // MARK: The pads

    /// What one pad shows at a moment.
    struct PadLook {
        var level: CGFloat = 0       // 0 dark ... 1 fully lit
        var red: CGFloat = 0         // the wrong pad's red, 0 ... 1
        var pop: Double? = nil       // seconds since it lit: the icon's bounce
        var hop: CGFloat = 0         // the round's cheer: points up
        var shake: CGFloat = 0       // points sideways (a mistake)
        var cheer: CGFloat = 0       // the round's cheer: a green edge, 0 ... 1
        var face: Face = .calm
        var look: CGFloat = 0        // where its eyes glance, -1 (left) ... 1 (right)
        var cross = false            // a ✗ beside the icon
    }

    /// How bright the pads are drawn (a lit one always at full): dim under the title and result cards, a little
    /// dimmed while the sequence plays (the lit pad stands out, and "watch" looks different from her turn), full
    /// in her turn.
    static func fieldLight(_ e: MemoryEngine, at t: Double) -> CGFloat {
        let low: CGFloat = 0.42, watching: CGFloat = 0.74
        let age = t - e.phaseAt
        switch e.phase {
        case .title: return low
        case .over: return 1 - (1 - low) * smooth(age / 0.4)
        case .watch:
            let from: CGFloat = e.round == 1 ? low : 1
            return from + (watching - from) * smooth(age / 0.3)
        case .answer: return watching + (1 - watching) * smooth(age / MemoryEngine.turnSettle)
        case .cleared, .mistake: return 1
        }
    }

    static func padLook(_ e: MemoryEngine, _ i: Int, at t: Double) -> PadLook {
        var p = PadLook()
        let age = t - e.phaseAt
        // everyone's eyes go to the pad that is lit (or the right one, after a mistake)
        var focus: Int?
        switch e.phase {
        case .title, .over:
            break
        case .watch:
            if let l = e.playbackLight(at: t) {
                focus = l.pad
                if l.pad == i { p.level = l.level; p.pop = l.age; p.face = .sing }
            }
        case .answer, .cleared:
            if let f = e.flash, t - f.at < MemoryEngine.flashFor {
                focus = f.pad
                if f.pad == i {
                    let a = t - f.at
                    p.level = CGFloat(a < 0.1 ? 1 : max(0, 1 - (a - 0.1) / (MemoryEngine.flashFor - 0.1)))
                    p.pop = a; p.face = .sing
                }
            }
            if e.phase == .cleared {
                // the cheer: a green edge on every pad, and a little hop that runs along the row
                p.cheer = CGFloat(max(0, 1 - age / 0.8))
                let a = age - 0.3 - 0.07 * Double(i)
                if a > 0 && a < 0.36 { p.hop = 2.6 * CGFloat(sin(.pi * a / 0.36)); p.face = .sing }
            }
        case .mistake:
            focus = e.expectedPad
            p.face = .shocked
            if i == e.wrongPad {
                // a red flash and a shake, then it goes dark with a red edge and its ✗: the bright pad is the right one
                p.red = CGFloat(age < 0.12 ? 1 : max(0.28, 1 - (age - 0.12) / 0.35 * 0.72))
                if age < 0.45 { p.shake = 2.4 * CGFloat(sin(age * 55)) * CGFloat(1 - age / 0.45) }
                p.cross = true
            } else if i == e.expectedPad, age > 0.35 {
                // the one it should have been: it lights up and pulses
                let a = age - 0.35
                p.level = CGFloat(0.6 + 0.4 * cos(a * 2 * .pi / 0.5)) * CGFloat(min(1, a / 0.08))
                p.pop = a.truncatingRemainder(dividingBy: 0.5)
                p.face = .sing
            }
        }
        if let f = focus, f != i { p.look = f < i ? -1 : 1 }
        return p
    }

    /// The light spilling onto the wall around a lit pad.
    private static func drawSpill(_ r: NSRect, _ p: PadLook, _ i: Int) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let c = p.red > p.level ? red : MemoryOrgan(rawValue: i)!.color
        let k = max(p.level, p.red)
        g.saveGState()
        g.setBlendMode(.plusLighter)
        let halo = NSBezierPath(roundedRect: r.offsetBy(dx: p.shake, dy: 0).insetBy(dx: -1, dy: -1), xRadius: 9, yRadius: 9)
        c.withAlphaComponent(0.22 * k).setStroke(); halo.lineWidth = 5; halo.stroke()
        c.withAlphaComponent(0.4 * k).setStroke(); halo.lineWidth = 2.5; halo.stroke()
        g.restoreGState()
    }

    private static func drawPad(_ i: Int, _ p: PadLook, board: MemoryBoard, dim: CGFloat, icon: Bool = true) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let organ = MemoryOrgan(rawValue: i)!
        let c = organ.color
        let r = board.pad(i).offsetBy(dx: p.shake, dy: 0)
        let shape = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
        let lvl = p.level

        g.saveGState()
        g.setAlpha(dim)
        // the pad: a dark glass of its colour, filling with light
        c.withAlphaComponent(0.16 + 0.62 * lvl).setFill(); shape.fill()
        if lvl > 0.01 {
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [NSColor.white.withAlphaComponent(0.55 * lvl).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1])!
            let mid = CGPoint(x: r.midX, y: r.midY)
            g.drawRadialGradient(glow, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: max(r.height, min(r.width * 0.42, 60)), options: [])
            NSGraphicsContext.restoreGraphicsState()
        }
        if p.red > 0.01 { red.withAlphaComponent(0.78 * p.red).setFill(); shape.fill() }
        // a sheen along the top, so a dark pad still reads as a key
        NSColor.white.withAlphaComponent(0.07 + 0.1 * lvl).setFill()
        NSBezierPath(roundedRect: NSRect(x: r.minX + 5, y: r.minY + 1.6, width: r.width - 10, height: 1.2), xRadius: 0.6, yRadius: 0.6).fill()
        // the edge: its colour, white as it lights, red for the wrong one, green while a round cheers
        var edge = c.blended(withFraction: lvl * 0.7, of: .white) ?? c
        if p.cheer > 0 { edge = edge.blended(withFraction: p.cheer, of: green) ?? edge }
        if p.red > 0.01 { edge = red.blended(withFraction: 0.3 * p.red, of: .white) ?? red }
        let rim = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 7.5, yRadius: 7.5)
        edge.withAlphaComponent(0.5 + 0.5 * max(lvl, p.red, p.cheer)).setStroke()
        rim.lineWidth = 1 + 0.4 * max(lvl, p.cheer); rim.stroke()
        g.restoreGState()

        // the organ, bouncing when it lights
        guard icon else { return }
        let (centre, size) = organPlacement(i, p, board: board)
        drawOrgan(organ, at: centre, size: size, face: p.face, look: p.look, alpha: 0.4 + 0.6 * dim)
        if p.cross { drawCross(at: CGPoint(x: min(r.maxX - 9, r.midX + 19), y: r.midY)) }
    }

    /// Where an organ sits on its pad at a moment and how big (bouncing when it lights, hopping in the cheer).
    static func organPlacement(_ i: Int, _ p: PadLook, board: MemoryBoard) -> (centre: CGPoint, size: CGFloat) {
        let r = board.pad(i).offsetBy(dx: p.shake, dy: 0)
        let bump = p.pop.map { $0 < 0.3 ? CGFloat(sin(.pi * $0 / 0.3)) : 0 } ?? 0
        return (CGPoint(x: r.midX, y: r.midY + 0.5 - p.hop - 1.8 * bump), iconSize * (1 + 0.2 * bump))
    }

    private static func drawCross(at c: CGPoint) {
        let x = NSBezierPath()
        x.move(to: NSPoint(x: c.x - 3.2, y: c.y - 3.2)); x.line(to: NSPoint(x: c.x + 3.2, y: c.y + 3.2))
        x.move(to: NSPoint(x: c.x + 3.2, y: c.y - 3.2)); x.line(to: NSPoint(x: c.x - 3.2, y: c.y + 3.2))
        x.lineCapStyle = .round
        NSColor(srgbRed: 0.35, green: 0.0, blue: 0.05, alpha: 0.8).setStroke(); x.lineWidth = 3.6; x.stroke()
        red.blended(withFraction: 0.35, of: .white)!.setStroke(); x.lineWidth = 2; x.stroke()
    }

    // MARK: The status: whose turn it is, and the round

    private static let font1 = NSFont.systemFont(ofSize: 12, weight: .bold)
    private static let font2 = NSFont.systemFont(ofSize: 9, weight: .semibold)

    private static let cheers = ["nice!", "bravo Loulou!", "sharp!", "yalla, next!", "brainy!", "on fire!"]

    /// The two lines of the status for a moment (also used by the harness to check they fit).
    static func statusLines(_ e: MemoryEngine, at t: Double) -> (top: String, topColor: NSColor, bottom: String, bottomColor: NSColor) {
        let dimWhite = NSColor.white.withAlphaComponent(0.6)
        switch e.phase {
        case .title:
            return e.best > 0 ? ("Round \(e.best)", .white, "your best", dimWhite) : ("First game", .white, "good luck!", dimWhite)
        case .watch:
            return ("Watch…", cyanText, "round \(e.round)", dimWhite)
        case .answer:
            return ("Your turn", .white, "round \(e.round)", dimWhite)
        case .cleared:
            // "new best!" once, the moment she gets past her old best round (in a first game every round would be one)
            let record = e.bestAtStart > 0 && e.cleared == e.bestAtStart
            return ("Round \(e.round)", green, record ? "new best!" : cheers[(e.round - 1) % cheers.count], record ? gold : green.withAlphaComponent(0.8))
        case .mistake:
            return (e.timedOut ? "Time's up" : "Oops!", e.timedOut ? Palette.warn : red, "round \(e.round)", dimWhite)
        case .over:
            return ("Game over", .white, "round \(e.round)", dimWhite)
        }
    }

    private static func drawStatus(_ e: MemoryEngine, at t: Double, board: MemoryBoard) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let s = statusLines(e, at: t)
        let x = board.status.minX
        // the top line pops in when it changes to "Your turn" or "Round N ✓"
        let age = t - e.phaseAt
        let pop: CGFloat = (e.phase == .answer || e.phase == .cleared) && age < 0.25 ? 0.75 + 0.25 * backOut(CGFloat(age / 0.25)) : 1
        g.saveGState()
        g.translateBy(x: x, y: 9.5); g.scaleBy(x: pop, y: pop); g.translateBy(x: -x, y: -9.5)
        let w = text(s.top, font1, s.topColor, x: x, y: 2.5)
        if e.phase == .cleared { drawTick(at: CGPoint(x: x + w + 7, y: 10.2), color: green) }
        g.restoreGState()

        let w2 = text(s.bottom, font2, s.bottomColor, x: x, y: 16.6)
        // progress: one dot per step of the round, filled as the playback goes (cyan) or as she answers (white)
        guard e.phase == .watch || e.phase == .answer else { return }
        let done = e.phase == .watch ? (e.playbackLight(at: t).map { $0.step + 1 } ?? (t >= e.playbackEnd ? e.round : stepsShown(e, at: t))) : e.entered
        let room = board.status.maxX - (x + w2 + 5)
        if CGFloat(e.round) * 4.6 <= room {
            for k in 0..<e.round {
                let c = CGPoint(x: x + w2 + 6.5 + CGFloat(k) * 4.6, y: 22.4)
                let on = k < done
                (e.phase == .watch ? cyanText : NSColor.white).withAlphaComponent(on ? 0.95 : 0.25).setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)).fill()
            }
        } else {
            text("\(done)/\(e.round)", font2, (e.phase == .watch ? cyanText : NSColor.white).withAlphaComponent(0.9), x: x + w2 + 4, y: 16.6)
        }
    }

    /// Steps already shown in the playback at `t` (between two lights).
    private static func stepsShown(_ e: MemoryEngine, at t: Double) -> Int {
        guard t >= e.playAt else { return 0 }
        return min(e.round, Int((t - e.playAt) / MemoryEngine.period(round: e.round)) + 1)
    }

    private static func drawTick(at c: CGPoint, color: NSColor) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: c.x - 3.6, y: c.y + 0.2)); p.line(to: NSPoint(x: c.x - 1.0, y: c.y + 2.8)); p.line(to: NSPoint(x: c.x + 4.0, y: c.y - 3.2))
        p.lineWidth = 2.1; p.lineCapStyle = .round; p.lineJoinStyle = .round
        color.setStroke(); p.stroke()
    }

    // MARK: The title and result cards

    /// The card's two lines for the title or the result (nil while playing).
    static func cardLines(_ e: MemoryEngine) -> (top: String, bottom: String, gold: Bool)? {
        switch e.phase {
        case .title:
            return ("🧠 Memory Rounds — repeat the sequence", "tap to start", false)
        case .over:
            if e.newBest { return ("New best: round \(e.round)!", "tap to play again", true) }
            if e.timedOut { return ("Time's up in round \(e.round)  ·  best \(e.best)", "tap to play again", false) }
            if e.round <= 1 { return ("Not this time  ·  best \(e.best)", "tap to play again", false) }
            return ("Reached round \(e.round)  ·  best \(e.best)", "tap to play again", false)
        default:
            return nil
        }
    }

    /// Where the card sits and the font its top line gets (a long one shrinks before it would leave the field).
    static func cardFrame(_ top: String, _ bottom: String, board: MemoryBoard) -> (rect: NSRect, font: NSFont) {
        let room = board.field.width - 12
        var size: CGFloat = 12.5
        var font = NSFont.systemFont(ofSize: size, weight: .semibold)
        while size > 9, width(top, font) + 30 > room {
            size -= 0.5
            font = NSFont.systemFont(ofSize: size, weight: .semibold)
        }
        let w = min(room, max(width(top, font), width(bottom, cardFont2)) + 30).rounded()
        return (NSRect(x: (board.field.midX - w / 2).rounded(), y: 2, width: w, height: 26), font)
    }

    private static let cardFont2 = NSFont.systemFont(ofSize: 9, weight: .medium)

    private static func drawCard(_ e: MemoryEngine, at t: Double, board: MemoryBoard) {
        guard let lines = cardLines(e), let g = NSGraphicsContext.current?.cgContext else { return }
        let (r, font) = cardFrame(lines.top, lines.bottom, board: board)
        let age = e.phase == .over ? t - e.phaseAt : 10
        let pop = CGFloat(min(max(age / 0.35, 0), 1))
        let k = 0.6 + 0.4 * backOut(pop)
        g.saveGState()
        g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: k, y: k); g.translateBy(x: -r.midX, y: -r.midY)
        g.setAlpha(min(1, pop * 1.6))
        let box = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor.black.withAlphaComponent(0.8).setFill(); box.fill()
        (lines.gold ? gold : Palette.accent).withAlphaComponent(0.9).setStroke(); box.lineWidth = 1; box.stroke()
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byTruncatingTail
        let a1: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: lines.gold ? gold : NSColor.white, .paragraphStyle: para]
        let a2: [NSAttributedString.Key: Any] = [.font: cardFont2, .foregroundColor: lavender.withAlphaComponent(0.85), .paragraphStyle: para]
        let h1 = (lines.top as NSString).size(withAttributes: a1).height
        (lines.top as NSString).draw(in: NSRect(x: r.minX + 8, y: 9.6 - h1 / 2, width: r.width - 16, height: h1), withAttributes: a1)
        let h2 = (lines.bottom as NSString).size(withAttributes: a2).height
        (lines.bottom as NSString).draw(in: NSRect(x: r.minX + 8, y: 15.6, width: r.width - 16, height: h2), withAttributes: a2)
        g.restoreGState()
        // a new best: sparkles keep popping at the card's ends while it settles
        if lines.gold && age < MemoryEngine.overSettle {
            for (j, x) in [r.minX + 6, r.maxX - 6, r.minX + r.width * 0.3, r.maxX - r.width * 0.3].enumerated() {
                let a = age - 0.15 - Double(j) * 0.18
                guard a > 0 else { continue }
                MascotArt.drawSparkles(age: CGFloat(a.truncatingRemainder(dividingBy: 0.75)), feet: CGPoint(x: x, y: 27), scale: 0.75)
            }
        }
    }

    // MARK: The attending (the mug, at the right end)

    static func attendingPose(_ e: MemoryEngine, at t: Double) -> (pose: MascotPose, sparkles: CGFloat?) {
        var pose = MascotPose()
        pose.outfit = Wardrobe.current
        pose.headphones = Wardrobe.headphones
        var sparkles: CGFloat?
        let age = t - e.phaseAt
        switch e.phase {
        case .title:
            pose.look = -0.7
        case .watch:
            pose.look = -1
            if let l = e.playbackLight(at: t) {
                pose.look = -1 + 0.13 * CGFloat(l.pad)                                     // it follows the lights
                if l.age < 0.16 { pose.squash = 0.2 * CGFloat(1 - l.age / 0.16) }          // a little nod on each
            }
        case .answer:
            pose.look = -0.6
            if let f = e.flash, t - f.at < MemoryEngine.flashFor { pose.mood = .happy }
        case .cleared:
            pose.mood = .happy
            if age < 0.45 {
                let u = CGFloat(age / 0.45)
                pose.lift = 3 * sin(.pi * u); pose.squash = -0.15 * sin(.pi * u)
            }
            sparkles = CGFloat(age)
        case .mistake:
            pose.mood = .surprised
            pose.look = -1
            if age < 0.4 { pose.jitter = 1.2 * CGFloat(sin(age * 60)) * CGFloat(1 - age / 0.4) }
        case .over:
            if e.newBest {
                let settled = age >= MemoryEngine.overSettle
                pose.mood = settled ? .happy : .excited
                if !settled && age < 1.3 { pose.wave = CGPoint(x: min(1, age / 0.2), y: sin(age * 12)) }
                if !settled { sparkles = CGFloat(age.truncatingRemainder(dividingBy: 0.8)) }
            } else if e.timedOut {
                pose.mood = .asleep; pose.zStep = 1
            } else {
                pose.look = -0.7
            }
        }
        return (pose, sparkles)
    }

    static func attendingFeet(_ board: MemoryBoard) -> CGPoint { CGPoint(x: board.mugX, y: 28.5) }
    static let attendingHeight: CGFloat = 17

    private static func drawAttending(_ e: MemoryEngine, at t: Double, board: MemoryBoard) {
        let (pose, sparkles) = attendingPose(e, at: t)
        let feet = attendingFeet(board)
        MascotArt.draw(pose, feet: feet, height: attendingHeight)
        if let s = sparkles { MascotArt.drawSparkles(age: s, feet: feet) }
    }

    // MARK: The organs, drawn in a 20-unit box centred on 0,0 (y grows downward)

    static func drawOrgan(_ o: MemoryOrgan, at c: CGPoint, size: CGFloat, face: Face = .calm, look: CGFloat = 0, alpha: CGFloat = 1) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        let layer = alpha < 0.999
        // the faded organ goes through a transparency layer (its overlapping parts must not show through each other),
        // kept to the organ's own box: an unbounded layer is the whole bar (~2000 x 60 pixels) for every dim pad, and
        // four of those were most of a 60 fps frame
        if layer { g.setAlpha(alpha); g.beginTransparencyLayer(in: organBox(at: c, size: size), auxiliaryInfo: nil) }
        defer { if layer { g.endTransparencyLayer() } }
        if iconStyle == .emoji {
            let font = NSFont(name: "Apple Color Emoji", size: size * 0.84) ?? NSFont.systemFont(ofSize: size * 0.84)
            let s = o.emoji as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font]
            let sz = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: c.x - sz.width / 2, y: c.y - sz.height / 2), withAttributes: attrs)
            return
        }
        g.translateBy(x: c.x, y: c.y)
        g.scaleBy(x: size / 20, y: size / 20)
        switch o {
        case .heart: heart(face, look: look)
        case .lungs: lungs(face, look: look)
        case .brain: brain(face, look: look)
        case .bone:  bone(face, look: look)
        case .eye:   eye(face, look: look)
        }
    }

    /// Everything an organ paints at `size` (its 20-unit box, the strokes that go past it, the emoji's line) lies in
    /// this square; the harness paints every organ in every face unclipped and checks it.
    static func organBox(at c: CGPoint, size: CGFloat) -> CGRect {
        let r = size * 0.75
        return CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// A filled shape the mug's way: a faint light rim, a thin dark edge, a top-to-bottom gradient. The edge is
    /// stroked UNDER the fill, so a shape made of several overlapping pieces (a bone, a bumpy brain) has one outline.
    private static func blob(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor, edge: NSColor, y0: CGFloat, y1: CGFloat,
                             e: CGFloat = 0.8, rim: CGFloat = 0.9) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        p.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.2).setStroke(); p.lineWidth = 2 * (e + rim); p.stroke()
        edge.setStroke(); p.lineWidth = 2 * e; p.stroke()
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// A tube (a vessel, the windpipe): a dark edge, then its colour.
    private static func tube(_ p: NSBezierPath, width w: CGFloat, fill: NSColor, edge: NSColor, e: CGFloat = 0.75) {
        p.lineCapStyle = .round; p.lineJoinStyle = .round
        edge.setStroke(); p.lineWidth = w + 2 * e; p.stroke()
        fill.setStroke(); p.lineWidth = w; p.stroke()
    }

    private static func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
    }

    /// Two eyes and a mouth. calm: dot eyes with a glint and a small smile; sing (lit): ^ ^ and an open mouth;
    /// shocked: big eyes and an "o". `look` moves the eyes toward the pad that is lit.
    private static func face(_ f: Face, _ l: CGPoint, _ r: CGPoint, mouth: CGPoint?, eye er: CGFloat = 1.15, look: CGFloat,
                             mouthWidth mw: CGFloat = 2.6, blush: Bool = true) {
        let ink = MascotArt.ink
        let m = mouth ?? CGPoint(x: (l.x + r.x) / 2, y: l.y)
        let dx = f == .sing ? 0 : look * 0.5
        if blush {
            MascotArt.blush.setFill()
            for p in [l, r] {
                let out: CGFloat = p.x < m.x ? -0.7 : 0.7
                oval(CGPoint(x: p.x + out + dx * 0.4, y: p.y + 2.0), 1.5, 0.8).fill()
            }
        }
        switch f {
        case .calm, .shocked:
            let k: CGFloat = f == .shocked ? 1.3 : 1
            for p in [l, r] {
                ink.setFill(); oval(CGPoint(x: p.x + dx, y: p.y), er * k, er * k).fill()
                NSColor.white.setFill(); oval(CGPoint(x: p.x + dx + er * 0.25 * k, y: p.y - er * 0.4 * k), er * 0.38 * k, er * 0.38 * k).fill()
            }
        case .sing:
            for p in [l, r] {
                let a = NSBezierPath()
                a.move(to: NSPoint(x: p.x - er * 1.2, y: p.y + er * 0.55))
                a.curve(to: NSPoint(x: p.x + er * 1.2, y: p.y + er * 0.55),
                        controlPoint1: NSPoint(x: p.x - er * 0.55, y: p.y - er * 1.3), controlPoint2: NSPoint(x: p.x + er * 0.55, y: p.y - er * 1.3))
                a.lineWidth = 0.95; a.lineCapStyle = .round
                ink.setStroke(); a.stroke()
            }
        }
        guard mouth != nil else { return }
        let mx = m.x + dx * 0.6
        switch f {
        case .calm:
            let s = NSBezierPath()
            s.move(to: NSPoint(x: mx - mw / 2, y: m.y))
            s.curve(to: NSPoint(x: mx + mw / 2, y: m.y), controlPoint1: NSPoint(x: mx - mw / 4, y: m.y + 1.2), controlPoint2: NSPoint(x: mx + mw / 4, y: m.y + 1.2))
            s.lineWidth = 0.85; s.lineCapStyle = .round
            ink.setStroke(); s.stroke()
        case .sing:
            let w = mw * 1.05, h: CGFloat = 2.3
            let s = NSBezierPath()
            s.move(to: NSPoint(x: mx - w / 2, y: m.y - 0.3))
            s.line(to: NSPoint(x: mx + w / 2, y: m.y - 0.3))
            s.curve(to: NSPoint(x: mx - w / 2, y: m.y - 0.3), controlPoint1: NSPoint(x: mx + w / 2, y: m.y + h * 1.3), controlPoint2: NSPoint(x: mx - w / 2, y: m.y + h * 1.3))
            ink.setFill(); s.fill()
            NSColor(srgbRed: 1, green: 0.5, blue: 0.6, alpha: 1).setFill()
            oval(CGPoint(x: mx, y: m.y + h * 0.62), w * 0.22, h * 0.22).fill()
        case .shocked:
            ink.setFill(); oval(CGPoint(x: mx, y: m.y + 0.5), 0.8, 1.0).fill()
        }
    }

    /// A point along a cubic curve.
    private static func bez(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p3: CGPoint, _ u: CGFloat) -> CGPoint {
        let v = 1 - u
        let a = v * v * v, b = 3 * v * v * u, c = 3 * v * u * u, d = u * u * u
        return CGPoint(x: a * p0.x + b * c1.x + c * c2.x + d * p3.x, y: a * p0.y + b * c1.y + c * c2.y + d * p3.y)
    }

    /// The heart: a chubby heart with its great vessels on top (the blue vena cava, the aortic arch and its three
    /// branches), so it reads as the organ, not just the symbol.
    private static func heart(_ f: Face, look: CGFloat) {
        let edge = rgb(0.42, 0.03, 0.10)
        let vein = rgb(0.45, 0.64, 1.0), veinEdge = rgb(0.10, 0.16, 0.42)
        let cava = NSBezierPath()
        cava.move(to: NSPoint(x: -3.7, y: -1.5)); cava.line(to: NSPoint(x: -3.7, y: -7.8))
        tube(cava, width: 2.6, fill: vein, edge: veinEdge)
        let branches = NSBezierPath()
        for (x0, x1) in [(1.1, 0.5), (2.7, 2.8), (4.3, 5.0)] as [(CGFloat, CGFloat)] {
            branches.move(to: NSPoint(x: x0, y: -7.8)); branches.line(to: NSPoint(x: x1, y: -10.3))
        }
        tube(branches, width: 1.5, fill: rgb(0.95, 0.32, 0.38), edge: edge, e: 0.65)
        let arch = NSBezierPath()
        arch.move(to: NSPoint(x: 0.0, y: -1.5)); arch.line(to: NSPoint(x: 0.0, y: -5.6))
        arch.curve(to: NSPoint(x: 5.3, y: -5.0), controlPoint1: NSPoint(x: 0.0, y: -10.0), controlPoint2: NSPoint(x: 5.3, y: -10.0))
        arch.line(to: NSPoint(x: 5.3, y: -2.5))
        tube(arch, width: 3.0, fill: rgb(0.95, 0.32, 0.38), edge: edge)
        let body = MascotArt.heartPath(center: CGPoint(x: 0, y: 1.9), size: 17.2)
        blob(body, rgb(1.0, 0.47, 0.50), rgb(0.86, 0.14, 0.22), edge: edge, y0: -4, y1: 9.6)
        NSColor.white.withAlphaComponent(0.5).setFill()
        oval(CGPoint(x: -5.6, y: -1.2), 1.5, 0.9).fill()
        face(f, CGPoint(x: -3.0, y: 2.2), CGPoint(x: 3.0, y: 2.2), mouth: CGPoint(x: 0, y: 4.6), look: look)
    }

    /// The lungs: two pink lobes on the windpipe, one eye on each.
    private static func lungs(_ f: Face, look: CGFloat) {
        let edge = rgb(0.50, 0.10, 0.28)
        let pale = rgb(1.0, 0.93, 0.93), paleEdge = rgb(0.55, 0.28, 0.38)
        let pipe = NSBezierPath()
        pipe.move(to: NSPoint(x: 0, y: -9.7)); pipe.line(to: NSPoint(x: 0, y: -3.0))
        for s in [-1.0, 1.0] as [CGFloat] {
            pipe.move(to: NSPoint(x: 0, y: -3.4))
            pipe.curve(to: NSPoint(x: s * 3.9, y: 0.4), controlPoint1: NSPoint(x: s * 0.7, y: -1.6), controlPoint2: NSPoint(x: s * 2.7, y: -0.7))
        }
        tube(pipe, width: 2.4, fill: pale, edge: paleEdge)
        paleEdge.withAlphaComponent(0.75).setStroke()
        for y in [-8.3, -6.7, -5.1] as [CGFloat] {
            let ring = NSBezierPath(); ring.move(to: NSPoint(x: -1.0, y: y)); ring.line(to: NSPoint(x: 1.0, y: y))
            ring.lineWidth = 0.55; ring.stroke()
        }
        for s in [-1.0, 1.0] as [CGFloat] {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: s * 2.5, y: -6.3))
            p.curve(to: NSPoint(x: s * 9.3, y: 5.4), controlPoint1: NSPoint(x: s * 7.6, y: -6.6), controlPoint2: NSPoint(x: s * 9.8, y: -0.8))
            p.curve(to: NSPoint(x: s * 1.6, y: 8.9), controlPoint1: NSPoint(x: s * 8.9, y: 8.9), controlPoint2: NSPoint(x: s * 4.4, y: 9.7))
            p.curve(to: NSPoint(x: s * 2.5, y: -6.3), controlPoint1: NSPoint(x: s * 0.3, y: 5.2), controlPoint2: NSPoint(x: s * 1.3, y: -1.6))
            p.close()
            blob(p, rgb(1.0, 0.75, 0.85), rgb(0.94, 0.44, 0.65), edge: edge, y0: -6.4, y1: 9.2)
            NSColor.white.withAlphaComponent(0.45).setFill()
            oval(CGPoint(x: s * 6.4, y: -2.0), 0.8, 1.7).fill()
        }
        face(f, CGPoint(x: -5.2, y: 2.6), CGPoint(x: 5.2, y: 2.6), mouth: nil, look: look, blush: false)
    }

    /// The brain, from the side: a bumpy dome with its folds, the cerebellum and the brainstem behind.
    private static func brain(_ f: Face, look: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let edge = rgb(0.30, 0.12, 0.50)
        let back = rgb(0.80, 0.62, 0.98)
        let stem = NSBezierPath()
        stem.move(to: NSPoint(x: 2.4, y: 3.6)); stem.curve(to: NSPoint(x: 3.4, y: 9.5), controlPoint1: NSPoint(x: 2.6, y: 6.2), controlPoint2: NSPoint(x: 3.0, y: 8.0))
        tube(stem, width: 2.8, fill: back, edge: edge)
        let cb = oval(CGPoint(x: 6.6, y: 5.0), 3.4, 2.6)
        blob(cb, back, rgb(0.58, 0.36, 0.90), edge: edge, y0: 2.4, y1: 7.6)
        edge.withAlphaComponent(0.55).setStroke()
        for dy in [-0.6, 0.9] as [CGFloat] {
            let s = NSBezierPath(); s.move(to: NSPoint(x: 4.4, y: 5.0 + dy)); s.curve(to: NSPoint(x: 9.4, y: 4.4 + dy), controlPoint1: NSPoint(x: 6.0, y: 6.0 + dy), controlPoint2: NSPoint(x: 8.0, y: 5.6 + dy))
            s.lineWidth = 0.5; s.stroke()
        }
        let dome = NSBezierPath(ovalIn: NSRect(x: -9.7, y: -6.6, width: 19.0, height: 12.4))
        for (x, y, r) in [(-6.7, -2.6, 3.3), (-3.6, -5.2, 3.5), (0.4, -6.2, 3.6), (4.4, -5.4, 3.5), (7.3, -2.4, 3.0)] as [(CGFloat, CGFloat, CGFloat)] {
            dome.append(oval(CGPoint(x: x, y: y), r, r))
        }
        dome.append(oval(CGPoint(x: -3.2, y: 3.0), 5.6, 2.9))        // the temporal lobe
        blob(dome, rgb(0.90, 0.76, 1.0), rgb(0.64, 0.42, 0.96), edge: edge, y0: -9.6, y1: 6.0)
        // the folds, kept to the top and the back so the face has room
        NSGraphicsContext.saveGraphicsState()
        dome.addClip()
        edge.withAlphaComponent(0.7).setStroke()
        let folds: [[CGPoint]] = [
            [CGPoint(x: -6.2, y: -4.4), CGPoint(x: -4.6, y: -6.4), CGPoint(x: -2.2, y: -3.8), CGPoint(x: -0.6, y: -6.8)],
            [CGPoint(x: 1.2, y: -2.6), CGPoint(x: 2.6, y: -5.6), CGPoint(x: 4.6, y: -3.0), CGPoint(x: 6.0, y: -6.2)],
            [CGPoint(x: 3.0, y: 0.8), CGPoint(x: 5.0, y: -1.4), CGPoint(x: 7.0, y: 1.2), CGPoint(x: 8.8, y: -1.2)],
        ]
        for f in folds {
            let s = NSBezierPath(); s.move(to: f[0]); s.curve(to: f[3], controlPoint1: f[1], controlPoint2: f[2])
            s.lineWidth = 0.8; s.lineCapStyle = .round; s.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.5).setFill()
        oval(CGPoint(x: -5.4, y: -3.9), 1.4, 0.8).fill()
        _ = g
        face(f, CGPoint(x: -5.2, y: 0.6), CGPoint(x: -1.0, y: 0.6), mouth: CGPoint(x: -3.1, y: 3.0), look: look, mouthWidth: 2.2)
    }

    /// The bone: a chubby cartoon bone, tilted, with a face on the shaft.
    private static func bone(_ f: Face, look: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.rotate(by: -0.3)
        let p = NSBezierPath(roundedRect: NSRect(x: -6.8, y: -3.1, width: 13.6, height: 6.2), xRadius: 1.5, yRadius: 1.5)
        for sx in [-1.0, 1.0] as [CGFloat] {
            for sy in [-1.0, 1.0] as [CGFloat] { p.append(oval(CGPoint(x: sx * 7.0, y: sy * 2.35), 3.0, 3.0)) }
        }
        blob(p, rgb(1.0, 0.98, 0.92), rgb(0.93, 0.82, 0.62), edge: rgb(0.45, 0.32, 0.18), y0: -5.4, y1: 5.4)
        NSColor.white.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: NSRect(x: -5.6, y: -2.3, width: 5.0, height: 0.9), xRadius: 0.45, yRadius: 0.45).fill()
        face(f, CGPoint(x: -2.4, y: -0.1), CGPoint(x: 2.4, y: -0.1), mouth: CGPoint(x: 0, y: 1.9), eye: 1.0, look: look, mouthWidth: 2.0)
    }

    /// The eye: an eyeball with lashes, its cyan iris looking toward the pad that is lit.
    private static func eye(_ f: Face, look: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let lid = rgb(0.10, 0.20, 0.32)
        let open: CGFloat = f == .shocked ? 1.15 : (f == .sing ? 1.08 : 1.0)
        let p0 = CGPoint(x: -9.6, y: 0.6), p3 = CGPoint(x: 9.6, y: 0.6)
        let u1 = CGPoint(x: -5.2, y: -8.4 * open), u2 = CGPoint(x: 5.2, y: -8.4 * open)
        let almond = NSBezierPath()
        almond.move(to: p0)
        almond.curve(to: p3, controlPoint1: u1, controlPoint2: u2)
        almond.curve(to: p0, controlPoint1: CGPoint(x: 5.0, y: 7.4 * open), controlPoint2: CGPoint(x: -5.0, y: 7.4 * open))
        almond.close()
        blob(almond, .white, rgb(0.84, 0.90, 0.97), edge: lid, y0: -6, y1: 6)
        // the iris and pupil, inside the lids
        NSGraphicsContext.saveGraphicsState()
        almond.addClip()
        let ic = CGPoint(x: look * 2.8, y: 0.0)
        let ir: CGFloat = f == .sing ? 4.9 : 4.6
        let iris = oval(ic, ir, ir)
        NSGraphicsContext.saveGraphicsState()
        iris.addClip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [rgb(0.55, 0.95, 1.0).cgColor, rgb(0.06, 0.52, 0.84).cgColor] as CFArray, locations: [0, 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: 0, y: ic.y - ir), end: CGPoint(x: 0, y: ic.y + ir), options: [])
        NSGraphicsContext.restoreGraphicsState()
        rgb(0.02, 0.25, 0.42).setStroke(); iris.lineWidth = 0.7; iris.stroke()
        let pr: CGFloat = f == .shocked ? 1.2 : (f == .sing ? 2.5 : 2.1)
        MascotArt.ink.setFill(); oval(ic, pr, pr).fill()
        NSColor.white.setFill()
        oval(CGPoint(x: ic.x - 1.7, y: ic.y - 1.9), 1.15, 1.15).fill()
        oval(CGPoint(x: ic.x + 1.6, y: ic.y + 1.5), 0.5, 0.5).fill()
        NSGraphicsContext.restoreGraphicsState()
        // a heavier upper lid, and three lashes
        let lashes = NSBezierPath()
        lashes.move(to: p0); lashes.curve(to: p3, controlPoint1: u1, controlPoint2: u2)
        for (u, dx) in [(0.3, -1.2), (0.5, 0.0), (0.7, 1.2)] as [(CGFloat, CGFloat)] {
            let a = bez(p0, u1, u2, p3, u)
            lashes.move(to: a); lashes.line(to: CGPoint(x: a.x + dx, y: a.y - 2.2))
        }
        lashes.lineCapStyle = .round; lashes.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.3).setStroke(); lashes.lineWidth = 2.4; lashes.stroke()   // so they show on a dark pad
        lid.setStroke(); lashes.lineWidth = 1.1; lashes.stroke()
    }

    // MARK: Helpers

    @discardableResult
    private static func text(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, y: CGFloat) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
        return (s as NSString).size(withAttributes: attrs).width
    }

    static func width(_ s: String, _ font: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }

    private static func smooth(_ x: Double) -> CGFloat { let u = CGFloat(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }

    private static func backOut(_ x: CGFloat) -> CGFloat {
        let u = min(max(x, 0), 1) - 1
        return 1 + u * u * (2.7 * u + 1.7)
    }

    /// The status's two fonts (the harness checks every line fits its room).
    static var statusFonts: (NSFont, NSFont) { (font1, font2) }
}

// MARK: - The view

/// The whole game on the bar. An NSButton (a plain NSView never gets Touch Bar taps); the tap arrives on the
/// RELEASE, in the button's action, and its x comes from the current event.
final class MemoryView: NSButton {

    static let bestKey = "game.memory.best"
    /// Known to fit any bar (the greeting's and the disco's width); the host widens it to the whole bar (~988 pt).
    static let preferredWidth: CGFloat = 572
    static let fps: Double = 60

    let engine: MemoryEngine
    private let defaults: UserDefaults

    /// The ‹ button (the first 28 pt) was tapped. The game has already gone back to its title.
    var onExit: (() -> Void)?
    /// Every tap, wherever it lands (the bar's idle clock).
    var onTouch: (() -> Void)?
    /// A trackpad tap: light (false) when a pad lights in the playback and on her taps; firm (true) on a mistake,
    /// the time running out, and the tap that clears a round.
    var onHaptic: ((Bool) -> Void)?
    /// The clock; the preview replaces it and calls tick() itself.
    var now: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// Where the notable moments go (start, game over, leaving mid-game). Never per tap.
    var log: (String) -> Void = { Log.write($0) }

    /// Off screen: no timers at all. Back on screen mid-game, the round's sequence plays again from the start.
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if !paused { handle(engine.resume(at: now())) }
            schedule()
            needsDisplay = true
        }
    }

    /// From the first tap until the result card (the host should hold back the idle screen meanwhile).
    var isInGame: Bool { engine.inGame }
    /// A frame clock is running (only while something moves).
    var isTicking: Bool { frameTimer != nil }
    /// The running frame clock's period (nil: none). For the preview, which steps its virtual clock by it.
    var frameInterval: TimeInterval? { frameTimer?.timeInterval }
    /// When the one-shot timer (her answer's time-out) will fire, if one is set.
    private(set) var wakeAt: CFTimeInterval?
    /// Frames really drawn (the host can log it: an item too wide for the bar is silently left out and draws nothing).
    private(set) var framesDrawn = 0

    private var frameTimer: Timer?
    private var wakeTimer: Timer?
    private var toldNoPosition = false

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: MemoryBoard.height) }

    init(defaults: UserDefaults = .standard, random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.defaults = defaults
        engine = MemoryEngine(best: defaults.integer(forKey: Self.bestKey), random: random)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.preferredWidth, height: MemoryBoard.height))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        wantsLayer = true
        target = self
        action = #selector(tapped)
        engine.onBest = { [weak self] best in self?.defaults.set(best, forKey: Self.bestKey) }
    }

    required init?(coder: NSCoder) { fatalError("MemoryView is made in code") }

    deinit {
        frameTimer?.invalidate()
        wakeTimer?.invalidate()
    }

    // MARK: Input

    @objc private func tapped() {
        let e = NSApp.currentEvent
        let x = Self.x(of: e, in: self)
        if x == nil && !toldNoPosition {
            toldNoPosition = true
            log("memory: a tap without a position (event type \(e.map { String($0.type.rawValue) } ?? "none"))")
        }
        tap(atX: x)
    }

    /// A tap at `x` along the bar (nil: the bar did not say where; it can still start a game, never answer).
    func tap(atX x: CGFloat?) {
        onTouch?()
        if paused { paused = false }            // a tap means she can see it (the host should have unpaused it)
        let board = MemoryBoard(width: bounds.width)
        if let x, board.isBack(x) { leave(); return }
        handle(engine.tap(pad: x.flatMap { board.pad(at: $0) }, at: now()))
        needsDisplay = true
        schedule()
    }

    private func leave() {
        if engine.inGame { log("memory: left at round \(engine.round) (\(engine.cleared) cleared, best round \(engine.best))") }
        engine.reset()
        stopTimers()
        needsDisplay = true
        onExit?()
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

    private func handle(_ events: [MemoryEngine.Event]) {
        for ev in events {
            switch ev {
            case .started:
                log("memory: start (best round \(engine.best))")
            case .lit, .good:
                onHaptic?(false)
            case .cleared, .wrong, .timeUp:
                onHaptic?(true)
            case .over(let round, let cleared, let newBest):
                log("memory: game over at round \(round) (\(cleared) cleared, best round \(engine.best)\(newBest ? ", NEW BEST" : "")\(engine.timedOut ? ", time ran out" : ""))")
            case .yourTurn, .ignored:
                break
            }
        }
    }

    // MARK: Clock: frames only while something moves; one wake-up for the time-out; nothing while paused

    /// Moves the game on to now and redraws. The frame timer calls it; so does the preview.
    func tick() {
        guard !paused else { return }
        handle(engine.advance(to: now()))
        needsDisplay = true
        schedule()
    }

    private func schedule() {
        guard !paused else { stopTimers(); return }
        let t = now()
        if engine.isAnimating(at: t) {
            wakeTimer?.invalidate(); wakeTimer = nil; wakeAt = nil
            guard frameTimer == nil else { return }
            // .common modes: a default-mode timer freezes while a touch is being tracked
            let tm = Timer(timeInterval: 1.0 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(tm, forMode: .common)
            frameTimer = tm
            return
        }
        frameTimer?.invalidate(); frameTimer = nil
        guard let w = engine.nextWake() else { wakeTimer?.invalidate(); wakeTimer = nil; wakeAt = nil; return }
        guard wakeAt != w else { return }
        wakeTimer?.invalidate()
        let tm = Timer(timeInterval: max(0.01, w - t + 0.01), repeats: false) { [weak self] _ in
            self?.wakeTimer = nil; self?.wakeAt = nil
            self?.tick()
        }
        RunLoop.main.add(tm, forMode: .common)
        wakeTimer = tm
        wakeAt = w
    }

    private func stopTimers() {
        frameTimer?.invalidate(); frameTimer = nil
        wakeTimer?.invalidate(); wakeTimer = nil; wakeAt = nil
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
        // the moment the game was last moved on to: a redraw for any other reason shows the same picture
        MemoryArt.draw(engine, at: engine.clock, in: bounds)
    }
}
