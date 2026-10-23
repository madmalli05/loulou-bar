import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// Memory Rounds, proved offscreen: the rules and the timeline in virtual time (the sequence grows by one and always
// plays whole, every light on time and exactly once, taps during the playback ignored, right and wrong answers, the
// time-out, game over, the best round), that the view's frames run at 60 fps and only while something moves (NO timer
// while she thinks or while it is paused), where a tap's x lands at 988 and 572 pt, both hosts, a frame's cost at 60 fps
// in a 2x bitmap and through a layer-backed window, that a faded organ's transparency layer (kept to the organ's box)
// holds all of it, that nothing pokes out of the bar, every line of text fits, stills of every state at real size at
// both widths, the organs drawn vs emoji, and a GIF of a bot that clears 6 rounds and then gets one wrong.
//
//   bash tools/preview.sh game_memory out.png    -> out.png (real 2x pixels), -zoom.png, -organs.png, -game.gif

func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 12) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat, flipped: Bool = true, _ body: () -> Void) {
    let cg = g.cgContext
    cg.saveGState()
    if flipped { cg.translateBy(x: origin.x, y: origin.y + h * s); cg.scaleBy(x: s, y: -s) }
    else       { cg.translateBy(x: origin.x, y: origin.y);         cg.scaleBy(x: s, y: s) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: flipped)
    body()
    NSGraphicsContext.restoreGraphicsState()
    cg.restoreGState()
}
func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

/// A seeded random source, so every run plays the same sequences.
func seeded(_ seed: UInt64) -> () -> Double {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
}

// The harness never touches the app's real best score or its log.
let suite = "ca.loulou.preview.memory"
func freshDefaults(best: Int = 0) -> UserDefaults {
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    if best > 0 { d.set(best, forKey: MemoryView.bestKey) }
    return d
}

/// A MemoryView on a virtual clock. run() moves time the way the run loop would: a frame every period of the view's
/// frame timer (1/60 s) while it runs, its one-shot timer at its moment, and nothing at all otherwise.
final class Rig {
    var clock: Double = 100
    let view: MemoryView
    let defaults: UserDefaults
    var logs: [String] = []
    var haptics: [(firm: Bool, at: Double)] = []
    var touches = 0, exits = 0, ticks = 0, wakes = 0
    var e: MemoryEngine { view.engine }

    init(width: CGFloat = 988, best: Int = 0, seed: UInt64 = 7) {
        defaults = freshDefaults(best: best)
        view = MemoryView(defaults: defaults, random: seeded(seed))
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] firm in self.haptics.append((firm, self.clock)) }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onExit = { [unowned self] in self.exits += 1 }
    }

    func run(_ dt: Double, onFrame: (() -> Void)? = nil) {
        let end = clock + dt
        while clock < end - 1e-9 {
            if let frame = view.frameInterval {
                clock = min(end, clock + frame)
                view.tick(); ticks += 1
                onFrame?()
            } else if let w = view.wakeAt, w + 0.01 <= end {
                clock = max(clock, w + 0.01)
                view.tick(); wakes += 1
                onFrame?()
            } else {
                clock = end
            }
        }
    }
    func padX(_ i: Int) -> CGFloat { MemoryBoard(width: view.bounds.width).pad(i).midX }
    func tapPad(_ i: Int) { view.tap(atX: padX(i)) }
    func waitTurn(onFrame: (() -> Void)? = nil) {
        if e.phase == .title || e.phase == .over { tapPad(2) }
        var n = 0
        while e.phase != .answer { run(1.0 / 30, onFrame: onFrame); n += 1; precondition(n < 20000, "never reached her turn") }
    }
    /// Her turn, answered right: `think` before the first tap, `pace` between taps.
    func answer(think: Double = 0.6, pace: Double = 0.42, onFrame: (() -> Void)? = nil) {
        waitTurn(onFrame: onFrame)
        run(think, onFrame: onFrame)
        let seq = e.sequence
        for (k, p) in seq.enumerated() {
            if k > 0 { run(pace, onFrame: onFrame) }
            tapPad(p)
        }
    }
    func pixels(flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
        let W = view.bounds.width
        let (b, g) = newSheet(Int(W * scale), Int(30 * scale))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: scale, height: 30, flipped: flipped) { view.draw(view.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
}

// ============================================================ 1. the rules and the timeline (pure engine)
print("the rules and the timeline (pure engine, virtual clock):")
do {
    let e = MemoryEngine(best: 0, random: seeded(1))
    check("it starts on the title, and nothing happens there by itself", e.phase == .title && e.advance(to: 50).isEmpty && !e.isAnimating(at: 50) && e.nextWake() == nil)
    let ev = e.tap(pad: 3, at: 100)
    check("the first tap starts a game: one pad, Watch, the first light 0.75 s later", ev == [.started] && e.round == 1 && e.phase == .watch && abs(e.playAt - 100.75) < 1e-9)
    check("reaching round 1 is saved as the best round (1), but is no record", e.best == 1 && !e.newBest)
}

// the speed table
do {
    var rows: [String] = []
    var ok = true
    for r in 1...16 {
        let on = MemoryEngine.onTime(round: r), gap = MemoryEngine.gapTime(round: r)
        if r > 1 && (on > MemoryEngine.onTime(round: r - 1) || gap > MemoryEngine.gapTime(round: r - 1)) { ok = false }
        if [1, 2, 3, 5, 8, 10, 12, 16].contains(r) { rows.append(String(format: "r%d %.2f+%.2f", r, on, gap)) }
    }
    print("  each light + the dark after it (s): " + rows.joined(separator: "  "))
    check("0.45 s a light in round 1, never slower in a later round, never under 0.28 s (gaps 0.22 -> 0.12)",
          ok && MemoryEngine.onTime(round: 1) == 0.45 && MemoryEngine.onTime(round: 40) == 0.28 && MemoryEngine.gapTime(round: 1) == 0.22 && MemoryEngine.gapTime(round: 40) == 0.12)
}

/// Plays a perfect game for `rounds` rounds with advance() at `fps` (+ jitter), answering 0.3 s apart; returns every
/// light seen: the round, the step, the pad, how late after its time it fired, and per round the measured durations.
struct Light { let round: Int; let step: Int; let pad: Int; let late: Double }
func perfectGame(seed: UInt64, rounds: Int, fps: Double = MemoryView.fps, jitter: ((Int) -> Double)? = nil)
    -> (lights: [Light], sequences: [[Int]], measured: [(on: Double, gap: Double)], badPad: Bool) {
    let e = MemoryEngine(best: 0, random: seeded(seed))
    var t = 100.0
    _ = e.tap(pad: nil, at: t)
    var lights: [Light] = [], sequences: [[Int]] = [], measured: [(Double, Double)] = []
    var badPad = false
    var step = 0, n = 0, measuredRound = 0
    _ = step
    while e.round <= rounds {
        if e.phase == .watch && measuredRound != e.round {
            // sample the light at 1 ms: how long each step is lit, and dark between two
            measuredRound = e.round
            var litMs = 0, darkMs = 0
            var u = e.playAt
            while u < e.playbackEnd - 1e-9 {
                if let l = e.playbackLight(at: u), l.step == 0 || l.step == 1 { if l.step == 0 { litMs += 1 } }
                else if u < e.lightTime(min(1, e.round - 1)) && e.round > 1 { darkMs += 1 }
                u += 0.001
            }
            measured.append((Double(litMs) / 1000, Double(darkMs) / 1000))
            sequences.append(e.sequence)
        }
        t += 1 / fps + (jitter?(n) ?? 0); n += 1
        for ev in e.advance(to: t) {
            if case .lit(let p) = ev {
                step = lights.last.map { $0.round == e.round ? $0.step + 1 : 0 } ?? 0
                if p != e.sequence[step] { badPad = true }
                lights.append(Light(round: e.round, step: step, pad: p, late: t - e.lightTime(step)))
            }
        }
        if e.phase == .answer {
            let seq = e.sequence
            for (k, p) in seq.enumerated() {
                t += k == 0 ? 0.3 : 0.3
                _ = e.tap(pad: p, at: t)
            }
            if e.round >= rounds { break }
        }
    }
    return (lights, sequences, measured, badPad)
}

do {
    let g = perfectGame(seed: 11, rounds: 20)
    var perRound: [Int: [Light]] = [:]
    for l in g.lights { perRound[l.round, default: []].append(l) }
    let whole = (1...20).allSatisfy { r in (perRound[r]?.map { $0.step } ?? []) == Array(0..<r) }
    check("20 rounds: round N plays all N pads, each exactly once, in order (the whole sequence, every round)", whole && !g.badPad)
    let grows = zip(g.sequences, g.sequences.dropFirst()).allSatisfy { a, b in b.count == a.count + 1 && Array(b.prefix(a.count)) == a }
    check("the sequence grows by one pad a round, the earlier pads unchanged", grows && g.sequences.count == 20,
          "(round 6: \(g.sequences[5].map { MemoryOrgan(rawValue: $0)!.name }.joined(separator: " ")))")
    let worst = g.lights.map { $0.late }.max() ?? 99, earliest = g.lights.map { $0.late }.min() ?? -99
    check("every light fires within one frame (1/60 s) of its time (never early)", earliest >= -1e-9 && worst < 1.0 / MemoryView.fps + 1e-9, String(format: "(worst %.1f ms late)", worst * 1000))
    let onOK = g.measured.enumerated().allSatisfy { i, m in abs(m.on - MemoryEngine.onTime(round: i + 1)) < 0.003 }
    let gapOK = g.measured.enumerated().dropFirst().allSatisfy { i, m in abs(m.gap - MemoryEngine.gapTime(round: i + 1)) < 0.003 }
    check("measured: each pad is lit for its round's time, and dark between two for its gap", onOK && gapOK,
          String(format: "(round 1 %.3f s lit; round 10 %.3f s lit, %.3f s dark)", g.measured[0].on, g.measured[9].on, g.measured[9].gap))
    // late, uneven frames (a busy Mac): still every light once, in order
    let j = perfectGame(seed: 11, rounds: 12, jitter: { n in n % 7 == 3 ? 0.21 : (n % 5 == 0 ? 0.04 : 0) })
    var jr: [Int: [Int]] = [:]
    for l in j.lights { jr[l.round, default: []].append(l.step) }
    check("with late, uneven frames (up to 0.23 s): still every light once, in order", (1...12).allSatisfy { jr[$0] == Array(0..<$0) } && !j.badPad)
}

do {
    // taps while the sequence plays, while a round cheers, while a mistake shows: all ignored, nothing changes
    let e = MemoryEngine(best: 0, random: seeded(4))
    var t = 100.0
    _ = e.tap(pad: nil, at: t)
    var ignoredOK = true, tried = 0
    func answerAll() { for p in e.sequence { t += 0.3; _ = e.tap(pad: p, at: t) } }
    for _ in 0..<5 {
        while e.phase != .answer {
            t += 1.0 / 30
            if e.phase == .watch && t < e.playbackEnd - 1e-6 {
                let before = (e.entered, e.sequence, e.phase, e.round)
                for p in [e.sequence[0], (e.sequence[0] + 1) % 5] {
                    let ev = e.tap(pad: p, at: t)
                    tried += 1
                    if ev.last != .ignored || e.entered != before.0 || e.sequence != before.1 || e.phase != before.2 { ignoredOK = false }
                }
            } else { e.advance(to: t) }
        }
        answerAll()
        // the cheer: taps ignored
        let ev = e.tap(pad: e.sequence[0], at: t + 0.2)
        if ev.last != .ignored || e.phase != .cleared { ignoredOK = false }
        t += 0.2
    }
    check("taps during the playback, the lead-in and the cheer are ignored: no answer, no penalty", ignoredOK, "(\(tried) taps tried during playbacks)")
    // a tap outside the pads in her turn: ignored, no penalty
    while e.phase != .answer { t += 1.0 / 30; e.advance(to: t) }
    let off = e.tap(pad: nil, at: t + 0.1)
    check("in her turn, a tap that is on no pad is ignored (no penalty)", off == [.ignored] && e.phase == .answer && e.entered == 0)
    // right, right... then wrong
    t += 0.4
    let first = e.tap(pad: e.sequence[0], at: t)
    check("a right pad: .good, it flashes, the round goes on", first == [.good(e.sequence[0])] && e.entered == 1 && e.flash?.pad == e.sequence[0] && e.isAnimating(at: t + 0.1) && !e.isAnimating(at: t + 0.31))
    let want = e.sequence[1], wrong = (want + 2) % 5
    t += 0.4
    let w = e.tap(pad: wrong, at: t)
    check("a wrong pad: .wrong, the right one is remembered for showing", w == [.wrong(pad: wrong, expected: want)] && e.phase == .mistake && e.wrongPad == wrong && e.expectedPad == want)
    check("taps while the mistake shows are ignored", e.tap(pad: want, at: t + 0.5).last == .ignored && e.phase == .mistake)
    let over = e.advance(to: t + MemoryEngine.mistakeFor + 0.01)
    check("1.9 s later: game over at the round she was in", over == [.over(round: 6, cleared: 5, newBest: true)] && e.phase == .over,
          "(\(over))")
    check("the best is the round reached (6: she cleared 5)", e.best == 6)
    check("a tap on the result card within 0.6 s is a leftover: ignored", e.tap(pad: 0, at: t + MemoryEngine.mistakeFor + 0.3).last == .ignored && e.phase == .over)
    let again = e.tap(pad: 0, at: t + MemoryEngine.mistakeFor + 0.7)
    check("after that a tap plays again: a fresh one-pad sequence", again == [.started] && e.round == 1 && e.cleared == 0 && !e.newBest && e.phase == .watch)
}

do {
    // the best: beaten -> saved at once; equalled or worse -> unchanged, no NEW BEST
    let r = Rig(best: 3)
    r.answer(); r.answer()              // cleared 2: reached 3 = equals the best
    check("reaching her best round again is not a record", r.e.best == 3 && !r.e.newBest && r.defaults.integer(forKey: MemoryView.bestKey) == 3)
    r.answer()                          // cleared 3: reached 4
    check("going past it is: saved to UserDefaults \"game.memory.best\" the moment it happens", r.e.best == 4 && r.e.newBest && r.defaults.integer(forKey: MemoryView.bestKey) == 4)
    r.waitTurn(); r.run(0.5); r.tapPad((r.e.sequence[0] + 1) % 5); r.run(2.5)
    check("the game ends with NEW BEST on the card", r.e.phase == .over && MemoryArt.cardLines(r.e)?.gold == true, "(\"\(MemoryArt.cardLines(r.e)?.top ?? "")\")")
    r.run(1); r.tapPad(1); r.waitTurn(); r.run(0.4); r.tapPad((r.e.sequence[0] + 1) % 5); r.run(2.5)
    check("a worse game leaves the best alone", r.e.best == 4 && !r.e.newBest && r.defaults.integer(forKey: MemoryView.bestKey) == 4 && MemoryArt.cardLines(r.e)?.gold == false,
          "(\"\(MemoryArt.cardLines(r.e)?.top ?? "")\")")
    let fresh = MemoryView(defaults: r.defaults, random: seeded(2))
    check("a new view reads the best back", fresh.engine.best == 4)
}

do {
    // her time runs out
    let e = MemoryEngine(best: 0, random: seeded(8))
    var t = 100.0
    _ = e.tap(pad: nil, at: t)
    while e.phase != .answer { t += 1.0 / 30; e.advance(to: t) }
    let turn = e.phaseAt
    check("her turn sets one wake-up: the time-out, 20 s after her turn began", e.nextWake() == turn + 20)
    _ = e.advance(to: turn + 19.9)
    check("19.9 s of thinking: still her turn", e.phase == .answer)
    let late = e.advance(to: turn + 20.05)
    check("20 s with no tap: time's up, the right pad shows, then game over", late == [.timeUp(expected: e.sequence[0])] && e.phase == .mistake && e.timedOut && e.wrongPad == nil)
    e.advance(to: turn + 25)
    check("...and the result card", e.phase == .over)
    // a tap resets it
    let f = MemoryEngine(best: 0, random: seeded(9))
    t = 100; _ = f.tap(pad: nil, at: t)
    f.answerFirstRoundForTest(&t)
    while f.phase != .answer { t += 1.0 / 30; f.advance(to: t) }
    let start = f.phaseAt
    _ = f.tap(pad: f.sequence[0], at: start + 15)
    check("each right tap gives her another 20 s", f.nextWake() == start + 35 && f.advance(to: start + 34).isEmpty && f.phase == .answer)
}

do {
    // random: every pad equally likely, never out of range
    let e = MemoryEngine(best: 0, random: seeded(21))
    var counts = [Int](repeating: 0, count: 5)
    var t = 0.0
    for _ in 0..<4000 { t += 1000; _ = e.tap(pad: nil, at: t); counts[e.sequence[0]] += 1; e.reset() }
    let spread = counts.map { abs(Double($0) / 800 - 1) }.max()!
    check("the pads come up evenly (4,000 first pads)", spread < 0.08, "(\(counts))")
    var edgeOK = true
    for v in [0.0, 0.2, 0.999999, 1.0, 1.5, -0.1] {
        let x = MemoryEngine(best: 0, random: { v }); _ = x.tap(pad: nil, at: 1)
        if !(0..<5).contains(x.sequence[0]) { edgeOK = false }
    }
    check("even a random source at its edges (0, 1.0, out of range) gives a real pad", edgeOK)
}

// ============================================================ 2. the view's clock: frames only while something moves
print("\nthe clock: frames only while something moves; nothing while she thinks or when paused:")
do {
    let built = MemoryView()
    check("MemoryView() (the app's way) is wired to take her taps", tapViewWiringProblem(built) == nil && gameWiringProblem(built) == nil,
          tapViewWiringProblem(built) ?? "")
    let r = Rig(best: 0, seed: 5)
    check("title: no timer at all", !r.view.isTicking && r.view.wakeAt == nil)
    r.run(30)
    check("30 s on the title: not a single frame", r.ticks == 0 && r.wakes == 0)
    r.tapPad(2)
    check("a tap starts the game and its frames (60 fps)", r.view.isTicking && r.view.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } == true,
          "(\(r.view.frameInterval.map { String(format: "every %.4f s", $0) } ?? "no timer"))")
    r.waitTurn(); r.run(0.3)
    check("her turn: frames stop once \"Your turn\" has popped in; one wake-up is set, for the time-out",
          !r.view.isTicking && r.view.wakeAt != nil && abs(r.view.wakeAt! - (r.e.lastInputAt + 20)) < 1e-6)
    var before = r.ticks
    r.run(10)
    check("10 s of thinking: not a single frame", r.ticks == before)
    r.tapPad(r.e.sequence[0])
    check("her tap: frames for the flash and the cheer", r.view.isTicking)
    r.answer()
    r.waitTurn(); r.run(0.5)
    r.tapPad(r.e.sequence[0])
    before = r.ticks
    r.run(0.4)
    let flashFrames = r.ticks - before
    check("a right tap mid-round: ~0.3 s of frames (60 fps), then still again (a new wake-up 20 s on)",
          !r.view.isTicking && flashFrames >= 17 && flashFrames <= 21 && abs((r.view.wakeAt ?? 0) - (r.e.lastInputAt + 20)) < 1e-6, "(\(flashFrames) frames)")
    r.tapPad((r.e.sequence[1] + 1) % 5)
    r.run(4)
    check("game over: the card settles, then no timer at all", r.e.phase == .over && !r.view.isTicking && r.view.wakeAt == nil)
    before = r.ticks
    r.run(60)
    check("60 s on the result card: not a single frame", r.ticks == before)

    // paused mid-playback
    let p = Rig(best: 0, seed: 6)
    p.answer(); p.answer()
    p.waitTurn(); p.answer(think: 0.3)          // round 3 cleared; round 4 coming
    while !(p.e.phase == .watch && p.e.playbackLight(at: p.clock)?.step == 1) { p.run(1.0 / 30) }
    let seq = p.e.sequence
    p.view.paused = true
    check("paused mid-playback: no timer at all", !p.view.isTicking && p.view.wakeAt == nil)
    let c = p.e.clock
    p.clock += 30; p.view.tick()
    check("a stray tick while paused moves nothing", p.e.clock == c)
    let lightsBefore = p.haptics.count
    p.view.paused = false
    check("back on screen: the round's whole sequence plays again from the start", p.e.phase == .watch && p.e.entered == 0 && p.e.sequence == seq
          && abs(p.e.playAt - (p.clock + MemoryEngine.firstLeadIn)) < 1e-9 && p.view.isTicking)
    p.waitTurn()
    check("...every pad of it (one light haptic each)", p.haptics.count - lightsBefore == seq.count, "(\(p.haptics.count - lightsBefore) of \(seq.count))")
    // paused in her turn
    p.run(0.5)
    p.view.paused = true
    check("paused in her turn: not even the time-out's wake-up", !p.view.isTicking && p.view.wakeAt == nil)
    p.clock += 600
    p.view.paused = false
    check("back 10 minutes later: no time-out; the round plays again for her", p.e.phase == .watch && !p.e.timedOut && p.e.sequence == seq)
    // paused while the mistake shows: back on screen, straight to the result
    p.waitTurn(); p.run(0.4); p.tapPad((p.e.sequence[0] + 1) % 5); p.run(0.3)
    p.view.paused = true; p.clock += 5; p.view.paused = false
    check("paused while a mistake shows: back on screen, the result card", p.e.phase == .over)
    // a tap on a paused view (the host forgot to unpause it): it wakes up rather than freezing mid-game
    let q = Rig(best: 0, seed: 7)
    q.view.paused = true
    q.tapPad(1)
    check("a tap on a paused view un-pauses it (a game can never freeze)", !q.view.paused && q.view.isTicking && q.e.phase == .watch)
}

// ============================================================ 3. haptics, the log, touches, the back button
print("\nhaptics, the log, touches and the back button (a bot clears 6 rounds, then gets the 4th pad of round 7 wrong):")
func botGame(width: CGFloat, best: Int, seed: UInt64, onFrame: ((Rig) -> Void)? = nil) -> Rig {
    let r = Rig(width: width, best: best, seed: seed)
    let f: () -> Void = { onFrame?(r) }
    onFrame?(r)
    r.run(1.2, onFrame: f)                      // the title (no frames: the GIF holds the picture)
    f()
    r.tapPad(2)
    for _ in 0..<6 { r.answer(onFrame: f) }
    r.waitTurn(onFrame: f)
    r.run(0.6, onFrame: f)
    for k in 0..<3 { if k > 0 { r.run(0.42, onFrame: f) }; r.tapPad(r.e.sequence[k]) }
    r.run(0.42, onFrame: f)
    r.tapPad((r.e.sequence[3] + 2) % 5)
    f()
    r.run(MemoryEngine.mistakeFor + MemoryEngine.overSettle + 1.5, onFrame: f)
    return r
}
do {
    let r = botGame(width: 988, best: 0, seed: 31)
    let light = r.haptics.filter { !$0.firm }.count, firm = r.haptics.filter { $0.firm }.count
    let wantLight = (1...7).reduce(0, +) + (1...6).map { $0 - 1 }.reduce(0, +) + 3
    check("light haptics: one per light in the playbacks (28) and per right tap that does not finish a round (18)", light == wantLight, "(\(light), expected \(wantLight))")
    check("firm haptics: the 6 taps that cleared a round and the mistake", firm == 7, "(\(firm))")
    check("every tap reached onTouch", r.touches == 1 + (1...6).reduce(0, +) + 4, "(\(r.touches) taps)")
    check("the log: the start and the game over, nothing per tap", r.logs.count == 2 && r.logs[0].hasPrefix("memory: start") && r.logs[1].hasPrefix("memory: game over at round 7"),
          "(\(r.logs.map { "\"\($0)\"" }.joined(separator: ", ")))")
    check("the best round reached (7) is saved", r.defaults.integer(forKey: MemoryView.bestKey) == 7)

    // the back button: at any moment, onExit; the game goes back to its title and stops its clock
    var backOK = true
    for phase in ["title", "watch", "answer", "cleared", "mistake", "over"] {
        let b = Rig(best: 2, seed: 3)
        switch phase {
        case "watch": b.tapPad(0); b.run(1.0)
        case "answer": b.waitTurn(); b.run(0.5)
        case "cleared": b.answer(); b.run(0.2)
        case "mistake": b.waitTurn(); b.run(0.4); b.tapPad((b.e.sequence[0] + 1) % 5); b.run(0.2)
        case "over": b.waitTurn(); b.run(0.4); b.tapPad((b.e.sequence[0] + 1) % 5); b.run(4)
        default: break
        }
        let wasInGame = b.view.isInGame
        b.view.tap(atX: 12)
        let logged = b.logs.contains { $0.hasPrefix("memory: left at round") }
        if b.exits != 1 || b.e.phase != .title || b.view.isTicking || b.view.wakeAt != nil || logged != wasInGame { backOK = false; print("    back failed in \(phase)") }
    }
    check("the ‹ button (x < 28) leaves from any state: onExit, back to the title, no timer; logged only mid-game", backOK)
}

// ============================================================ 4. where a tap lands
print("\nwhere a tap lands (a pad's whole column is its target):")
for w in [988, 572, 1000] as [CGFloat] {
    let b = MemoryBoard(width: w)
    var ok = true
    var runs: [(pad: Int?, from: CGFloat, to: CGFloat)] = []
    var x: CGFloat = 0
    while x < w {
        let pad = b.pad(at: x), back = b.isBack(x)
        if back != (x < MemoryBoard.backWidth) || (back && pad != nil) { ok = false }
        for i in 0..<5 where b.pad(i).minX <= x && x < b.pad(i).maxX && pad != i { ok = false }
        if x >= MemoryBoard.backWidth && x < b.field.minX - 4 && pad != nil { ok = false }        // the status
        if x >= b.field.maxX + 4 && pad != nil { ok = false }                                       // the mug
        if let last = runs.last, last.pad == pad { runs[runs.count - 1].to = x + 0.25 } else { runs.append((pad, x, x + 0.25)) }
        x += 0.25
    }
    // between two pads the boundary is the middle of the gap
    for i in 0..<4 {
        let mid = (b.pad(i).maxX + b.pad(i + 1).minX) / 2
        if b.pad(at: mid - 0.3) != i || b.pad(at: mid + 0.3) != i + 1 { ok = false }
    }
    let cols = runs.compactMap { r in r.pad.map { "\(MemoryOrgan(rawValue: $0)!.name) \(Int(r.from))-\(Int(r.to))" } }
    print("  \(Int(w)) pt: back 0-28, status \(Int(b.status.minX))-\(Int(b.field.minX - 4)), " + cols.joined(separator: ", ") + ", mug \(Int(b.field.maxX + 4))-\(Int(w))")
    check("at \(Int(w)) pt: each pad's own rect and half of each gap; nothing else is a pad", ok && runs.filter { $0.pad != nil }.count == 5,
          String(format: "(pads %.0f pt wide)", b.padWidth))
}
check("the narrowest bar (572 pt) still gives every pad a finger-sized column", MemoryBoard(width: 572).padWidth >= 70, String(format: "(%.0f pt)", MemoryBoard(width: 572).padWidth))
do {
    // the real path: the release event's position, converted into the view (it sits 8 pt into the bar)
    let win = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1004, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let v = MemoryView(defaults: freshDefaults(), random: seeded(1))
    v.frame = NSRect(x: 8, y: 0, width: 988, height: 30)
    win.contentView?.addSubview(v)
    var ok = true
    for target in [3.0, 140.0, 520.0, 981.0] as [CGFloat] {
        for type in [NSEvent.EventType.leftMouseUp, .leftMouseDown] {
            let ev = NSEvent.mouseEvent(with: type, location: NSPoint(x: 8 + target, y: 15), modifierFlags: [], timestamp: 0,
                                        windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
            if MemoryView.x(of: ev, in: v) != target { ok = false }
        }
    }
    let other = NSWindow(contentRect: NSRect(x: -4000, y: -3000, width: 100, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let foreign = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 50, y: 15), modifierFlags: [], timestamp: 0,
                                     windowNumber: other.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: win.windowNumber, context: nil,
                               characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)
    check("a release (or press) event's x is converted into the view; another window's or a key's gives none",
          ok && MemoryView.x(of: foreign, in: v) == nil && MemoryView.x(of: key, in: v) == nil && MemoryView.x(of: nil, in: v) == nil)
    // the view follows its bounds: widened from 572 to 988 mid-game, the pads move with it
    let r = Rig(width: 572, best: 0, seed: 12)
    r.waitTurn(); r.run(0.4)
    r.view.frame = NSRect(x: 0, y: 0, width: 988, height: 30)
    let want = r.e.sequence[0]
    r.view.tap(atX: MemoryBoard(width: 988).pad(want).midX)
    check("widened from 572 to 988 pt mid-game: a tap on the new pad positions answers right", r.e.phase == .cleared)
    r.view.frame = NSRect(x: 0, y: 0, width: 572, height: 30)
    let drawn = r.view.framesDrawn
    _ = r.pixels()
    check("framesDrawn counts every draw", r.view.framesDrawn == drawn + 1)
}

// ============================================================ 5. both hosts, frame cost, nothing pokes out, text fits
print("\nhosts, cost, edges and text:")
func moments(width: CGFloat) -> [(String, NSBitmapImageRep)] {
    var shots: [(String, NSBitmapImageRep)] = []
    let t = Rig(width: width, best: 4, seed: 41)
    shots.append(("title: her best round", t.pixels()))
    let t0 = Rig(width: width, best: 0, seed: 41)
    shots.append(("title: her first game", t0.pixels()))
    let a = Rig(width: width, best: 4, seed: 41)
    a.tapPad(2); a.run(MemoryEngine.firstLeadIn + 0.16)
    shots.append(("round 1: Watch… the first pad lights (glow + bounce)", a.pixels()))
    a.waitTurn(); a.run(0.5)
    shots.append(("round 1: her turn", a.pixels()))
    a.tapPad(a.e.sequence[0]); a.run(0.5)
    shots.append(("Round 1 ✓: the cheer runs along the pads", a.pixels()))
    a.answer(); a.answer()
    while !(a.e.phase == .watch && a.e.round == 4 && (a.e.playbackLight(at: a.clock).map { $0.step == 2 && $0.age > 0.08 } ?? false)) { a.run(1.0 / 30) }
    shots.append(("round 4: Watch… step 3 of 4 lit", a.pixels()))
    a.waitTurn(); a.run(0.6); a.tapPad(a.e.sequence[0]); a.run(0.07)
    shots.append(("round 4: her tap flashes its pad", a.pixels()))
    for k in 1..<4 { a.run(0.4); a.tapPad(a.e.sequence[k]) }
    a.run(0.45)
    shots.append(("Round 4 ✓: past her best (round 4) -> \"new best!\"", a.pixels()))
    a.waitTurn(); a.run(0.6); a.tapPad(a.e.sequence[0]); a.run(0.4)
    a.tapPad((a.e.sequence[1] + 2) % 5); a.run(0.1)
    shots.append(("a mistake: the wrong pad flashes red and shakes", a.pixels()))
    a.run(0.8)
    shots.append(("a mistake: the right one lights up", a.pixels()))
    a.run(1.0 + 0.5)
    shots.append(("NEW BEST: the card pops in with sparkles", a.pixels()))
    a.run(3)
    shots.append(("NEW BEST: settled (no timer)", a.pixels()))
    let b = Rig(width: width, best: 9, seed: 43)
    b.answer(); b.answer(); b.waitTurn(); b.run(0.5); b.tapPad((b.e.sequence[0] + 1) % 5); b.run(5)
    shots.append(("game over: the round reached and her best", b.pixels()))
    let c = Rig(width: width, best: 9, seed: 44)
    c.answer(); c.waitTurn(); c.run(25)
    shots.append(("time's up: the attending dozed off", c.pixels()))
    return shots
}

do {
    // both hosts: the same pixels through a bottom-up and a top-down host, at moments across a whole game
    var worstMax = 0, worstCount = 0, apart = 999.0, n = 0
    _ = botGame(width: 988, best: 3, seed: 51) { r in
        n += 1
        guard n % 23 == 0 else { return }
        let a = r.pixels(flipped: false), b = r.pixels(flipped: true)
        let len = a.bytesPerRow * a.pixelsHigh
        var maxD = 0, count = 0
        for k in 0..<len { let d = abs(Int(a.bitmapData![k]) - Int(b.bitmapData![k])); if d > 0 { count += 1; maxD = max(maxD, d) } }
        worstMax = max(worstMax, maxD); worstCount = max(worstCount, count)
        // and how far a picture is from its upside-down self (what a flipped draw would look like)
        let (fl, fg) = newSheet(b.pixelsWide, b.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: CGFloat(b.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        var tot = 0.0
        for k in 0..<len { tot += abs(Double(b.bitmapData![k]) - Double(fl.bitmapData![k])) }
        apart = min(apart, tot / Double(len))
    }
    check("identical pixels on a bottom-up and a top-down host (moments across a whole game)", worstMax == 0,
          String(format: "(worst: %d bytes differ, by at most %d; upside down would differ by %.1f / 255 on average)", worstCount, worstMax, apart))

    // the frame's cost at the busiest moments (988 pt, 60 fps): in a 2x bitmap (the stills' way), and through a
    // layer-backed window (the bar's way: Core Animation draws the view, as in tools/preview/drawcost.swift)
    var costs: [(String, Double)] = [], layered: [(String, Double)] = []
    var layerScale: CGFloat = 0
    let r = Rig(width: 988, best: 2, seed: 52)
    r.tapPad(0); r.run(MemoryEngine.firstLeadIn + 0.1)
    func cost(_ name: String) {
        let (_, g) = newSheet(1976, 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        for _ in 0..<10 { drawTopDown(g, origin: .zero, scale: 2, height: 30) { r.view.draw(r.view.bounds) } }
        let k = 200, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<k { drawTopDown(g, origin: .zero, scale: 2, height: 30) { r.view.draw(r.view.bounds) } }
        NSGraphicsContext.restoreGraphicsState()
        costs.append((name, (CFAbsoluteTimeGetCurrent() - t0) / Double(k) * 1000))
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
        root.wantsLayer = true
        win.contentView = root
        root.addSubview(r.view)
        win.orderFrontRegardless()
        r.view.needsDisplay = true; r.view.displayIfNeeded(); CATransaction.flush()
        var times: [Double] = []
        for _ in 0..<60 {
            r.view.needsDisplay = true
            let t0 = CACurrentMediaTime()
            r.view.displayIfNeeded()
            CATransaction.flush()
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        layerScale = win.backingScaleFactor
        r.view.removeFromSuperview(); win.orderOut(nil)
        times.sort()
        layered.append((name, times[times.count / 2]))
    }
    cost("a pad lit")
    r.waitTurn(); r.run(0.4); r.tapPad(r.e.sequence[0]); r.run(0.45); cost("the cheer")
    r.waitTurn(); r.run(0.4); r.tapPad((r.e.sequence[0] + 1) % 5); r.run(0.9); cost("a mistake")
    r.run(1.3); cost("the result card")
    let worst = costs.map { $0.1 }.max()!, worstLayer = layered.map { $0.1 }.max()!
    print("  frame cost, 2x bitmap, 988 pt: " + costs.map { String(format: "%@ %.2f ms", $0.0, $0.1) }.joined(separator: ", ")
          + String(format: " -> at most %.1f%% of a core at 60 fps", worst * 60 / 10))
    print(String(format: "  through a layer-backed window (%.0fx): ", layerScale) + layered.map { String(format: "%@ %.2f ms", $0.0, $0.1) }.joined(separator: ", ")
          + String(format: " -> at most %.1f%% of a core at 60 fps; frames run only while something moves", worstLayer * 60 / 10))
    check("a frame costs under 4 ms (at 60 fps, under 24% of a core, for seconds at a time)", worst < 4, String(format: "(%.2f ms)", worst))
    check("through a layer-backed window, a frame costs under 5 ms", worstLayer < 5, String(format: "(%.2f ms)", worstLayer))
}

do {
    // nothing pokes out of the bar: every organ at every frame of a game (bounce, cheer hop), painted unclipped
    // on a tall sheet, and the attending (hop, wave, sparkles) the same way
    var top = CGFloat.infinity, worstOrgan = "", widest: CGFloat = 0
    var mugTop = CGFloat.infinity, mugRight: CGFloat = 0, mugLeft = CGFloat.infinity
    let sc: CGFloat = 2, pad: CGFloat = 20
    func painted(_ w: CGFloat, _ draw: () -> Void) -> (top: CGFloat, left: CGFloat, right: CGFloat) {
        let (rep, g) = newSheet(Int(w * sc), Int((30 + 2 * pad) * sc))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: sc, height: 30 + 2 * pad) { draw() }
        NSGraphicsContext.restoreGraphicsState()
        let d = rep.bitmapData!
        var t = CGFloat.infinity, l = CGFloat.infinity, rr: CGFloat = -1
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide where d[y * rep.bytesPerRow + x * 4 + 3] > 40 {
            t = min(t, CGFloat(y) / sc - pad); l = min(l, CGFloat(x) / sc); rr = max(rr, CGFloat(x + 1) / sc)
        } }
        return (t, l, rr)
    }
    for w in [572, 988] as [CGFloat] {
        let board = MemoryBoard(width: w)
        var frame = 0
        _ = botGame(width: w, best: 2, seed: 61) { r in
            frame += 1
            let t = r.e.clock
            for i in 0..<5 {
                let look = MemoryArt.padLook(r.e, i, at: t)
                guard look.pop != nil || look.hop > 0 || frame % 40 == 0 else { continue }
                let (c, size) = MemoryArt.organPlacement(i, look, board: board)
                let p = painted(60) { MemoryArt.drawOrgan(MemoryOrgan(rawValue: i)!, at: CGPoint(x: 30, y: c.y + pad), size: size, face: look.face, look: look.look) }
                if p.top < top { top = p.top; worstOrgan = MemoryOrgan(rawValue: i)!.name }
                if w == 572 { widest = max(widest, p.right - p.left) }
            }
            guard frame % 2 == 0 else { return }
            let (pose, sparkles) = MemoryArt.attendingPose(r.e, at: t)
            let feet = MemoryArt.attendingFeet(board)
            let zone = w - board.field.maxX                       // the canvas is the bar's right end, from the last pad on
            let fx = feet.x - board.field.maxX
            let m = painted(zone) {
                MascotArt.draw(pose, feet: CGPoint(x: fx, y: feet.y + pad), height: MemoryArt.attendingHeight)
                if let s = sparkles { MascotArt.drawSparkles(age: s, feet: CGPoint(x: fx, y: feet.y + pad)) }
            }
            mugTop = min(mugTop, m.top); mugRight = max(mugRight, m.right - zone); mugLeft = min(mugLeft, m.left)
        }
    }
    check("the organs (bounce, cheer hop) stay under the bar's top edge", top >= 0, String(format: "(highest pixel %.1f pt from the top: the %@)", top, worstOrgan))
    check("...and inside their pads at 572 pt", widest <= MemoryBoard(width: 572).padWidth - 8, String(format: "(widest %.1f pt in a %.1f pt pad)", widest, MemoryBoard(width: 572).padWidth))
    check("the attending (hop, wave, sparkles) stays inside the bar and off the pads", mugTop >= 0 && mugRight <= 0 && mugLeft >= 1,
          String(format: "(top %.1f pt, %.1f pt from the right edge, %.1f pt clear of the last pad)", mugTop, -mugRight, mugLeft))
}

do {
    // a dim pad's organ goes through a transparency layer kept to MemoryArt.organBox (a whole-bar layer for each of four
    // dim pads was most of a 60 fps frame): every organ, in every face and glance, at rest and bounced, drawn or emoji,
    // painted unclipped, must lie inside that box, and the faded organ must look exactly as it did with the whole-bar layer
    let sc: CGFloat = 2
    var tightest: CGFloat = 99, tightWhat = ""
    for style in [MemoryArt.IconStyle.drawn, .emoji] {
        MemoryArt.iconStyle = style
        for o in MemoryOrgan.allCases {
            for f in [MemoryArt.Face.calm, .sing, .shocked] {
                for look in [-1, 0, 1] as [CGFloat] {
                    for size in [MemoryArt.iconSize, MemoryArt.iconSize * 1.2] {
                        let c = CGPoint(x: 30, y: 30)
                        let (rep, g) = newSheet(Int(60 * sc), Int(60 * sc))
                        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
                        drawTopDown(g, origin: .zero, scale: sc, height: 60) { MemoryArt.drawOrgan(o, at: c, size: size, face: f, look: look) }
                        NSGraphicsContext.restoreGraphicsState()
                        let d = rep.bitmapData!
                        var x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
                        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide where d[y * rep.bytesPerRow + x * 4 + 3] > 0 {
                            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                        } }
                        guard x1 >= 0 else { continue }
                        let box = MemoryArt.organBox(at: c, size: size)
                        let spare = min(CGFloat(x0) / sc - box.minX, box.maxX - CGFloat(x1 + 1) / sc,
                                        CGFloat(y0) / sc - box.minY, box.maxY - CGFloat(y1 + 1) / sc)
                        if spare < tightest {
                            tightest = spare
                            tightWhat = "\(style == .emoji ? "emoji " : "")\(o.name), \(f), look \(Int(look)), \(String(format: "%.1f", size)) pt"
                        }
                    }
                }
            }
        }
    }
    MemoryArt.iconStyle = .drawn
    check("every organ (each face and glance, at rest and bounced, drawn or emoji) lies inside the box its fade layer keeps",
          tightest >= 0, String(format: "(%.1f pt to spare at the tightest: %@)", tightest, tightWhat))
    var worst = 0, differ = 0
    for o in MemoryOrgan.allCases {
        for f in [MemoryArt.Face.calm, .shocked] {
            func paint(wholeLayer: Bool) -> NSBitmapImageRep {
                let (rep, g) = newSheet(Int(200 * sc), Int(30 * sc))
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
                drawTopDown(g, origin: .zero, scale: sc, height: 30) {
                    NSColor(srgbRed: 0.08, green: 0.02, blue: 0.14, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 200, height: 30).fill()
                    o.color.withAlphaComponent(0.3).setFill(); NSRect(x: 60, y: 2, width: 80, height: 26).fill()
                    let c = CGPoint(x: 100.4, y: 15.5)
                    if wholeLayer {
                        // the way it was: the alpha, then a layer as big as the whole drawing, the organ at full strength in it
                        let cg = NSGraphicsContext.current!.cgContext
                        cg.saveGState(); cg.setAlpha(0.65); cg.beginTransparencyLayer(auxiliaryInfo: nil)
                        MemoryArt.drawOrgan(o, at: c, size: MemoryArt.iconSize, face: f, look: 1)
                        cg.endTransparencyLayer(); cg.restoreGState()
                    } else {
                        MemoryArt.drawOrgan(o, at: c, size: MemoryArt.iconSize, face: f, look: 1, alpha: 0.65)
                    }
                }
                NSGraphicsContext.restoreGraphicsState()
                return rep
            }
            let a = paint(wholeLayer: true), b = paint(wholeLayer: false)
            for k in 0..<(a.bytesPerRow * a.pixelsHigh) {
                let dd = abs(Int(a.bitmapData![k]) - Int(b.bitmapData![k]))
                if dd > 0 { differ += 1; worst = max(worst, dd) }
            }
        }
    }
    check("a faded organ looks exactly as it did through a whole-bar layer (every organ, calm and shocked)", differ == 0,
          "(\(differ) bytes differ, by at most \(worst))")
}

do {
    // every line of text fits its room, at both widths, up to round 99
    let (f1, f2) = MemoryArt.statusFonts
    var worst: (String, CGFloat) = ("", -999)
    for w in [572, 988] as [CGFloat] {
        let b = MemoryBoard(width: w)
        for round in [1, 9, 10, 42, 99] {
            for line in ["Watch…", "Your turn", "Round \(round)", "Oops!", "Time's up", "Game over", "First game", "Round 99"] {
                let extra: CGFloat = line.hasPrefix("Round") ? 11 : 0                      // the tick after "Round N"
                let over = MemoryArt.width(line, f1) + extra - b.status.width
                if over > worst.1 { worst = ("\(line) at \(Int(w))", over) }
            }
            for line in ["round \(round)", "your best", "good luck!", "new best!", "bravo Loulou!", "yalla, next!", "on fire!"] {
                // the progress after "round N": dots while they fit, else "k/N"
                let w2 = MemoryArt.width(line, f2)
                let room = b.status.width - w2 - 5
                let progress = line.hasPrefix("round") ? (CGFloat(round) * 4.6 <= room ? CGFloat(round) * 4.6 + 1.5 : 4 + MemoryArt.width("\(round)/\(round)", f2)) : 0
                let over = w2 + progress - b.status.width
                if over > worst.1 { worst = ("\(line) at \(Int(w))", over) }
            }
        }
    }
    check("the status lines fit their room (both widths, up to round 99)", worst.1 <= 0, String(format: "(tightest: \"%@\", %.1f pt to spare)", worst.0, -worst.1))
    var cardOK = true, smallest: CGFloat = 99, tight = ""
    for w in [572, 988] as [CGFloat] {
        let b = MemoryBoard(width: w)
        for (l1, l2) in [("🧠 Memory Rounds — repeat the sequence", "tap to start"), ("New best: round 99!", "tap to play again"),
                         ("Reached round 99  ·  best 99", "tap to play again"), ("Not this time  ·  best 99", "tap to play again"),
                         ("Time's up in round 99  ·  best 99", "tap to play again")] {
            let (r, font) = MemoryArt.cardFrame(l1, l2, board: b)
            let fits = MemoryArt.width(l1, font) <= r.width - 16 + 0.5 && MemoryArt.width(l2, NSFont.systemFont(ofSize: 9, weight: .medium)) <= r.width - 16
            if !fits || r.minX < b.field.minX || r.maxX > b.field.maxX { cardOK = false }
            if font.pointSize < smallest { smallest = font.pointSize; tight = "\(l1) at \(Int(w))" }
        }
    }
    check("the title and result cards fit inside the pads' field, whole", cardOK && smallest >= 12, String(format: "(smallest title font %.1f pt: %@)", smallest, tight))
}

// ============================================================ 6. stills at real size, both widths
do {
    var sections: [(CGFloat, [(String, NSBitmapImageRep)])] = []
    for w in [988, 572] as [CGFloat] { sections.append((w, moments(width: w))) }
    // real 2x pixels, one under the other
    let rowH = 60 + 26
    let total = sections.reduce(0) { $0 + 34 + $1.1.count * rowH }
    let (sheet, g) = newSheet(1976 + 20, total + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    var y = CGFloat(sheet.pixelsHigh) - 6
    for (w, shots) in sections {
        y -= 30
        label("\(Int(w)) pt wide (the real bar's pixels, 2x)", 10, y, size: 18)
        for (name, rep) in shots {
            y -= CGFloat(rowH)
            label(name, 10, y + 62, size: 14)
            g.cgContext.draw(rep.cgImage!, in: CGRect(x: 10, y: y, width: w * 2, height: 60))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(sheet, outPath)

    // 572 pt, magnified 3x (nearest neighbour), to judge the details
    let shots = sections[1].1
    let mag: CGFloat = 3, zH = Int(60 * mag) + 30
    let (zoom, zg) = newSheet(Int(572 * 2 * mag) + 20, shots.count * zH + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = zg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: zoom.pixelsWide, height: zoom.pixelsHigh).fill()
    zg.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(zoom.pixelsHigh - (i + 1) * zH)
        label(s.0, 10, y0 + 60 * mag + 6, size: 18)
        zg.cgContext.draw(s.1.cgImage!, in: CGRect(x: 10, y: y0, width: 572 * 2 * mag, height: 60 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(zoom, path("zoom"))
}

// ============================================================ 7. the organs: drawn (with faces) vs Apple's emoji, at real size
do {
    let tileW: CGFloat = 52, tileH: CGFloat = 30
    let rows: [(String, MemoryArt.IconStyle, MemoryArt.Face, Bool)] = [
        ("drawn, resting", .drawn, .calm, false), ("drawn, lit (it sings)", .drawn, .sing, true), ("drawn, a mistake", .drawn, .shocked, false),
        ("emoji, resting", .emoji, .calm, false), ("emoji, lit", .emoji, .calm, true)]
    let (real, g) = newSheet(Int(tileW * 2) * 5 + 260, Int(tileH * 2) * rows.count)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: real.pixelsWide, height: real.pixelsHigh).fill()
    for (row, spec) in rows.enumerated() {
        let y0 = CGFloat(rows.count - 1 - row) * tileH * 2
        label(spec.0, 8, y0 + 22, size: 14)
        for (col, o) in MemoryOrgan.allCases.enumerated() {
            drawTopDown(g, origin: CGPoint(x: 260 + CGFloat(col) * tileW * 2, y: y0), scale: 2, height: tileH) {
                NSColor(srgbRed: 0.08, green: 0.02, blue: 0.14, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: tileW, height: tileH).fill()
                o.color.withAlphaComponent(spec.3 ? 0.78 : 0.16).setFill()
                NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: tileW - 4, height: tileH - 4), xRadius: 8, yRadius: 8).fill()
                MemoryArt.iconStyle = spec.1
                MemoryArt.drawOrgan(o, at: CGPoint(x: tileW / 2, y: 15.5), size: MemoryArt.iconSize, face: spec.2)
                MemoryArt.iconStyle = .drawn
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    // the same, magnified 4x beside nothing else: real pixels on top, magnified below
    let (sheet, sg) = newSheet(real.pixelsWide * 4, real.pixelsHigh * 4 + real.pixelsHigh + 20)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = sg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: sheet.pixelsWide, height: sheet.pixelsHigh).fill()
    sg.cgContext.draw(real.cgImage!, in: CGRect(x: 0, y: CGFloat(real.pixelsHigh * 4 + 20), width: CGFloat(real.pixelsWide), height: CGFloat(real.pixelsHigh)))
    sg.cgContext.interpolationQuality = .none
    sg.cgContext.draw(real.cgImage!, in: CGRect(x: 0, y: 0, width: CGFloat(real.pixelsWide * 4), height: CGFloat(real.pixelsHigh * 4)))
    NSGraphicsContext.restoreGraphicsState()
    save(sheet, path("organs"))
    print("  organs: drawn (picked: their colours match their pads and their faces react) vs emoji -> \(path("organs"))")
}

// ============================================================ 8. a GIF of a game: a bot clears 6 rounds, then gets one wrong
do {
    // pass 1 counts the distinct pictures (the game is seeded: pass 2 plays exactly the same one) and pass 2 writes each
    // picture when the next one arrives, with the time it stayed up, so no frames are kept in memory
    func play(_ each: @escaping (NSBitmapImageRep, Double) -> Void) -> Rig {
        var lastBytes: Data?
        return botGame(width: 988, best: 4, seed: 71) { r in
            let rep = r.pixels()
            let bytes = Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)
            if bytes == lastBytes { return }
            lastBytes = bytes
            each(rep, r.clock)
        }
    }
    var count = 0
    _ = play { _, _ in count += 1 }
    let gif = path("game", "gif")
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: gif) as CFURL, UTType.gif.identifier as CFString, count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    // GIF delays are in hundredths: keep the running total true, so the game plays at its real speed
    var pending: (CGImage, Double)?
    var first = 0.0, written = 0, added = 0
    func emit(until t: Double) {
        guard let (img, _) = pending else { return }
        let cs = max(2, Int(((t - first) * 100).rounded()) - written)
        written += cs; added += 1
        CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: Double(cs) / 100,
                                                                                        kCGImagePropertyGIFUnclampedDelayTime as String: Double(cs) / 100]] as CFDictionary)
    }
    let r = play { rep, t in
        if pending == nil { first = t }
        emit(until: t)
        pending = (rep.cgImage!, t)
    }
    emit(until: r.clock + 1.5)
    CGImageDestinationFinalize(dest)
    let size = (try? FileManager.default.attributesOfItem(atPath: gif)[.size] as? Int) ?? 0
    print(String(format: "\nGIF: %d distinct frames (%d written), %.1f s of game, %.1f MB, ends: %@", count, added, Double(written) / 100, Double(size) / 1e6, r.logs.last ?? "?"))
    check("the GIF holds every distinct picture of the game", added == count)
}

UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath), -zoom.png, -organs.png and -game.gif")
if failures > 0 { exit(1) }

// a helper the time-out test uses: clears round 1 with the clock it is given
extension MemoryEngine {
    func answerFirstRoundForTest(_ t: inout Double) {
        while phase != .answer { t += 1.0 / 30; advance(to: t) }
        for p in sequence { t += 0.3; _ = tap(pad: p, at: t) }
    }
}
