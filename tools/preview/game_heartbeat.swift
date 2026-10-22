import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// HEARTBEAT, proved offscreen (bash tools/preview.sh game_heartbeat out.png): the chart (count-in, tempo steps, pairs,
// dropped beats, the arrhythmia), the judging windows WITH the release compensation, combo and score, misses on dropped
// beats and stray taps, the flatline, the end of the song, the best score, the back button, the clock (no timer unless
// a song plays, none at all while paused), the haptic cues; bots that play whole songs through the view on a virtual
// clock (perfect, sloppy, human-like, drumming, idle); both hosts; a frame's cost; stills at real size at 988 and 572 pt
// and a GIF of a song.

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
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func ms(_ s: Double) -> String { String(format: "%.0f ms", s * 1000) }

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/heartbeat.png"
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

func seeded(_ seed: UInt64) -> () -> Double {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
}
struct Rng {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 7919 &+ 17 }
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(1e-9, next()), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) }
}

// the best score lives in a scratch defaults suite, never the real app's
let suite = "ca.loulou.preview.heartbeat"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)

typealias E = HeartbeatEngine
let comp = E.defaultCompensation
let W: CGFloat = HeartbeatView.preferredWidth, H: CGFloat = 30

/// A HeartbeatView on a virtual clock: taps are delivered at their exact release times, and the view's own tick runs at
/// 60 fps ONLY while the view says its timer is on (so a clock that fails to start or stop shows up as a broken song).
final class Rig {
    var clock: CFTimeInterval = 500
    let view: HeartbeatView
    var start: CFTimeInterval = 0
    var haptics: [(firm: Bool, at: Double)] = []
    var logs: [String] = []
    var exits = 0, touches = 0, ticks = 0
    var pending: [(at: CFTimeInterval, x: CGFloat?)] = []

    init(width: CGFloat = W, seed: UInt64 = 7, best: Int = 0) {
        defaults.set(best, forKey: HeartbeatView.bestKey)
        view = HeartbeatView(defaults: defaults)
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        view.now = { [unowned self] in self.clock }
        view.random = seeded(seed)
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] f in self.haptics.append((f, self.clock - self.start)) }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
    }
    var engine: HeartbeatEngine { view.engine }
    var songTime: Double { clock - start }

    func startSong(x: CGFloat = 400) { start = clock; view.handleTap(x: x, at: clock) }
    /// Taps to come, as release times in song time.
    func schedule(_ releases: [Double], x: CGFloat? = 400) {
        pending += releases.map { (start + $0, x) }
        pending.sort { $0.at < $1.at }
    }
    func run(until t: Double, fps: Double = 60) {
        while clock - start < t - 1e-9 {
            let next = min(clock + 1 / fps, start + t)
            while let p = pending.first, p.at <= next {
                pending.removeFirst()
                clock = max(clock, p.at)
                view.handleTap(x: p.x, at: p.at)
            }
            clock = next
            if view.isTicking { view.tick(); ticks += 1 }
        }
    }
}

/// A player: for each beat, when its finger lifts (relative to the beat), or nil to let it pass.
typealias Bot = (inout Rng, HeartbeatEngine.Beat) -> Double?
let perfectBot: Bot = { _, _ in comp }
/// Every tap 120 ms early or late (+-20 ms): a sloppy player who follows the beat.
let sloppyBot: Bot = { r, _ in comp + (r.next() < 0.5 ? -1 : 1) * (0.12 + 0.04 * (r.next() - 0.5)) }
/// Anywhere within +-120 ms of the beat.
let jitterBot: Bot = { r, _ in comp + 0.24 * (r.next() - 0.5) }
/// A careful human on the real bar: lands with a +-40 ms spread (sd) and lifts 95 +- 25 ms later (sd), 40-180 ms.
let humanBot: Bot = { r, _ in r.gauss() * 0.040 + min(0.18, max(0.04, 0.095 + 0.025 * r.gauss())) }

func play(seed: UInt64, width: CGFloat = W, bot: Bot, until: Double? = nil) -> Rig {
    let rig = Rig(width: width, seed: seed)
    rig.startSong()
    var rng = Rng(seed)
    var releases: [Double] = []
    for b in rig.engine.beats where b.isNote {
        if let until, b.time > until { break }
        if let d = bot(&rng, b) { releases.append(b.time + d) }
    }
    rig.schedule(releases)
    rig.run(until: rig.engine.songEnd + E.dischargeOutro + 1)
    return rig
}

// ============================================================ 1. the chart
print("the chart:")
do {
    let e = E(); e.random = seeded(1); e.start()
    let counts = e.beats.filter { if case .count = $0.kind { return true } else { return false } }.map { $0.time }
    check("a 3-beat count-in at 60 bpm: 1, 2, 3 s after the starting tap", counts == [1, 2, 3], "\(counts)")
    let notes = e.beats.filter { $0.isNote }
    check("the first beat to tap is at 4 s", notes.first?.time == E.firstNote)
    check("\(e.noteCount) beats to tap, \(e.droppedCount) dropped beats", e.noteCount == 91 && e.droppedCount == 7)
    let bpms = e.sections.map { $0.bpm }
    check("the tempo climbs in steps: \(bpms.map(String.init).joined(separator: " -> "))", bpms == [60, 75, 90, 105, 120, 135, 150])
    check("the song lasts about a minute", e.songEnd > 50 && e.songEnd < 65, String(format: "(%.1f s, the last beat at %.1f s)", e.songEnd, e.lastNoteTime))
    // regular sections keep their beat exactly
    var regular = true
    for (i, s) in e.sections.enumerated() where s.style != .afib {
        let slots = e.beats.filter { $0.section == i && $0.kind != .dub }.map { $0.time }
        for k in 1..<slots.count where abs(slots[k] - slots[k - 1] - 60 / Double(s.bpm)) > 1e-9 { regular = false }
    }
    check("every regular section keeps its beat exactly", regular)
    var minGap = 9.0
    for k in 1..<notes.count { minGap = min(minGap, notes[k].time - notes[k - 1].time) }
    check("no two beats to tap closer than a 105 bpm pair (0.286 s)", minGap >= 0.2857 - 1e-6, String(format: "(closest %.3f s)", minGap))
    let pairs = e.beats.filter { $0.kind == .dub }.count
    check("lub-dub pairs at 75, 90 and 105 bpm (\(pairs) of them)", pairs == 8 &&
          Set(e.beats.filter { $0.kind == .dub }.map { e.sections[$0.section].bpm }) == [75, 90, 105])
    let fi = e.sections.firstIndex { $0.style == .afib }!
    let af = e.beats.filter { $0.kind == .afib }.map { $0.time }
    let gaps = (1..<af.count).map { af[$0] - af[$0 - 1] } + [e.sections[fi + 1].start - af.last!]
    let mean = gaps.reduce(0, +) / Double(gaps.count)
    let sd = sqrt(gaps.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(gaps.count))
    check("the arrhythmia is irregular, but never too quick to tap", gaps.min()! >= 0.36 - 1e-9 && gaps.max()! <= 0.67 + 1e-9 && sd > 0.04,
          String(format: "(gaps %.2f-%.2f s, mean %.2f, sd %.2f)", gaps.min()!, gaps.max()!, mean, sd))
    let e2 = E(); e2.random = seeded(2); e2.start()
    let before = { (x: E) in x.beats.filter { $0.time < x.sections[fi].start + 0.01 }.map { $0.time } }
    check("another song: a new arrhythmia, the rest the same song", before(e) == before(e2) &&
          e.beats.filter { $0.kind == .afib }.map { $0.time } != e2.beats.filter { $0.kind == .afib }.map { $0.time })
    check("firm cues on the 7 tempo changes", e.firmBeats.count == 7 && e.firmBeats.allSatisfy { e.beats[$0].isNote })
}

// ============================================================ 2. the judging windows, with the release compensation
print("\njudging (a release is judged as if the finger landed \(ms(comp)) earlier):")
/// A fresh song, run up to just before beat `n` (the n-th beat to tap), then one tap released `d` after it.
func judge(note n: Int, release d: Double, compensation c: Double = comp) -> (E.Event?, E) {
    let e = E(); e.random = seeded(3); e.compensation = c; e.start()
    let notes = e.beats.indices.filter { e.beats[$0].isNote }
    // the beats before it are tapped perfectly, so nothing else is judged by this tap
    for i in notes.prefix(n) { e.tap(releasedAt: e.beats[i].time + c) }
    let ev = e.tap(releasedAt: e.beats[notes[n]].time + d).first { if case .judged = $0 { return true } else { return false } }
    return (ev, e)
}
func verdict(_ ev: E.Event?) -> String {
    guard case .judged(let j, let b, _)? = ev else { return "nothing" }
    return b == nil ? "\(j) (on no beat)" : "\(j)"
}
do {
    // the third beat (6 s, 60 bpm): its neighbours are a second away
    let cases: [(Double, String)] = [(0, "perfect"), (-0.074, "perfect"), (0.074, "perfect"), (-0.076, "good"), (0.076, "good"),
                                     (-0.159, "good"), (0.159, "good"), (-0.161, "miss (on no beat)"), (0.161, "miss (on no beat)")]
    var all = true, row: [String] = []
    for (err, want) in cases {
        let got = verdict(judge(note: 2, release: comp + err).0)
        if got != want { all = false }
        row.append(String(format: "%+.0f ms: %@", err * 1000, got))
    }
    check("PERFECT within +-75 ms, GOOD within +-160 ms, outside: a miss", all, "\n         " + row.joined(separator: ", "))
    check("a release exactly ON the beat counts as landing 90 ms early: GOOD, not PERFECT", verdict(judge(note: 2, release: 0).0) == "good")
    check("a release 90 ms after the beat (a finger that landed on it): PERFECT with error 0", {
        if case .judged(.perfect, _, let err?)? = judge(note: 2, release: comp).0 { return abs(err) < 1e-9 } else { return false } }())
    check("the compensation is a setting: at 0 ms a release on the beat is PERFECT", verdict(judge(note: 2, release: 0, compensation: 0).0) == "perfect")
    check("...and at 140 ms a release 90 ms after the beat is 50 ms early: still PERFECT", verdict(judge(note: 2, release: 0.09, compensation: 0.14).0) == "perfect")
    // the tightest place: a 105 bpm pair (0.286 s apart): each tap goes to the beat it is nearest
    let e = E(); e.random = seeded(3); e.start()
    let lub = e.beats.firstIndex { $0.kind == .lub && e.sections[$0.section].bpm == 105 }!
    for i in e.beats.indices where e.beats[i].isNote && i < lub { e.tap(releasedAt: e.beats[i].time + comp) }
    let a = e.tap(releasedAt: e.beats[lub].time + comp + 0.13)          // late for the lub, 0.156 s early for the dub
    let b = e.tap(releasedAt: e.beats[lub + 1].time + comp - 0.12)      // early for the dub
    check("a 105 bpm pair: 130 ms late on the lub, then 120 ms early on the dub: GOOD, GOOD (each to its own beat)",
          a.contains(.judged(.good, beat: lub, error: e.beats[lub].error)) && b.contains(.judged(.good, beat: lub + 1, error: e.beats[lub + 1].error)))
}

// ============================================================ 3. combo, score, health
print("\ncombo, score, health:")
do {
    let e = E(); e.random = seeded(4); e.start()
    let notes = e.beats.indices.filter { e.beats[$0].isNote }
    for i in notes.prefix(9) { e.tap(releasedAt: e.beats[i].time + comp) }
    let after9 = (e.score, e.combo, e.multiplier)
    e.tap(releasedAt: e.beats[notes[9]].time + comp)
    check("9 perfects: 900 points at x1; the 10th makes the combo 10 and is worth x2", after9 == (900, 9, 1) && e.score == 1100 && e.multiplier == 2,
          "(\(e.score) points, combo \(e.combo), x\(e.multiplier))")
    e.tap(releasedAt: e.beats[notes[10]].time + comp + 0.12)
    check("a GOOD is worth half (50 x2) and keeps the combo", e.score == 1200 && e.combo == 11)
    e.advance(to: e.beats[notes[11]].time + 0.3)
    check("a beat let through is a MISS: the combo is gone and the heart loses a third", e.combo == 0 && e.misses == 1 && abs(e.health - 0.66) < 1e-9,
          String(format: "(health %.2f)", e.health))
    // taps between the 60 bpm beats (half a second from each): on no beat at all
    let s = E(); s.random = seeded(4); s.start()
    let sn = s.beats.indices.filter { s.beats[$0].isNote }
    s.tap(releasedAt: s.beats[sn[0]].time + comp)
    s.tap(releasedAt: s.beats[sn[0]].time + 0.5 + comp)
    s.tap(releasedAt: s.beats[sn[1]].time + comp)
    s.tap(releasedAt: s.beats[sn[1]].time + 0.5 + comp)
    check("a tap between beats (on no beat at all) is a MISS too: drumming does not pay", s.misses == 2 && s.strayTaps == 2 && abs(s.health - 0.40) < 1e-9,
          String(format: "(health %.2f)", s.health))
    for i in sn[2..<8] { s.tap(releasedAt: s.beats[i].time + comp) }
    check("six perfects refill the heart (+0.08 each)", abs(s.health - 0.88) < 1e-9 && s.phase == .playing, String(format: "(health %.2f)", s.health))
    let full = E(); full.random = seeded(4); full.start()
    let fn = full.beats.indices.filter { full.beats[$0].isNote }
    for i in fn.prefix(5) { full.tap(releasedAt: full.beats[i].time + comp) }
    check("the heart never fills past full", full.health == 1)
    // the count-in is free, and so is the time after the last beat
    let c = E(); c.random = seeded(4); c.start()
    for t in [1.0, 2.0, 3.0, 3.5] { c.tap(releasedAt: t + comp) }
    check("tapping along with the count-in costs nothing", c.misses == 0 && c.combo == 0 && c.health == 1 && c.lastJudgement == nil)
}

// ============================================================ 4. dropped beats
print("\ndropped beats:")
do {
    let e = E(); e.random = seeded(5); e.start()
    let d = e.beats.firstIndex { $0.kind == .dropped }!
    for i in e.beats.indices where e.beats[i].isNote && i < d { e.tap(releasedAt: e.beats[i].time + comp) }
    let comboBefore = e.combo
    let ev = e.tap(releasedAt: e.beats[d].time + comp)
    check("tapping where the beat was dropped is a MISS (and it is marked on that beat)",
          ev.contains(.judged(.miss, beat: d, error: nil)) && e.droppedTaps == 1 && e.combo == 0, "(combo \(comboBefore) -> \(e.combo))")
    let p = play(seed: 5, bot: perfectBot)
    check("leaving every dropped beat alone costs nothing (a perfect song has no misses)", p.engine.misses == 0 && p.engine.droppedTaps == 0)
    // a player who taps every slot (dropped ones included), perfectly
    let rig = Rig(seed: 5); rig.startSong()
    rig.schedule(rig.engine.beats.filter { $0.isNote || $0.kind == .dropped }.map { $0.time + comp })
    rig.run(until: rig.engine.songEnd + 3)
    check("a player who taps the dropped beats too misses exactly those (\(rig.engine.droppedTaps) of 7)", rig.engine.droppedTaps == 7 && rig.engine.misses == 7,
          "(\(rig.engine.phase == .discharged ? "still discharged: the perfects in between refill the heart" : "flatlined at \(String(format: "%.1f", rig.engine.endTime)) s"))")
}

// ============================================================ 5. flatline, end of the song, best score
print("\nthe end of a song:")
do {
    let idle = Rig(seed: 6); idle.startSong(); idle.run(until: 12)
    let third = idle.engine.beats.filter { $0.isNote }[2].time
    let at = third + E.goodWindow + comp + E.missSlack
    check("nobody tapping: three misses in a row, and the flatline", idle.engine.phase == .flatline && idle.engine.misses == 3,
          String(format: "(at %.2f s: the third beat at %.0f s + its window + the compensation)", idle.engine.endTime, third))
    check("...exactly when the third beat's window closed", abs(idle.engine.endTime - at) < 1e-9)
    // two misses, recover, two misses: alive; one more: flatline
    let e = E(); e.random = seeded(6); e.start()
    let n = e.beats.indices.filter { e.beats[$0].isNote }
    e.advance(to: e.beats[n[1]].time + 0.5)
    for i in n[2..<8] { e.tap(releasedAt: e.beats[i].time + comp) }
    e.advance(to: e.beats[n[9]].time + 0.5)
    let alive = e.phase == .playing
    e.advance(to: e.beats[n[10]].time + 0.5)
    check("miss, miss, six perfects, miss, miss: still alive; one more miss: flatline", alive && e.phase == .flatline, String(format: "(health before the last %.2f)", 0.12))

    defaults.set(0, forKey: HeartbeatView.bestKey)
    let p = play(seed: 7, bot: perfectBot)
    let pe = p.engine
    check("the perfect player reaches the end: discharged home", pe.phase == .discharged && abs(pe.endTime - pe.songEnd) < 1e-9)
    check("...with all \(pe.noteCount) beats PERFECT and the full score", pe.perfects == pe.noteCount && pe.goods == 0 && pe.misses == 0 && pe.score == pe.perfectScore && pe.maxCombo == pe.noteCount,
          "(\(pe.score) points, combo \(pe.maxCombo))")
    check("...a new best, saved under game.heartbeat.best", pe.newBest && defaults.integer(forKey: "game.heartbeat.best") == pe.score)
    let worse = Rig(seed: 8, best: pe.score); worse.startSong(); worse.run(until: 15)
    check("a worse song keeps the best", worse.engine.phase == .flatline && !worse.engine.newBest && defaults.integer(forKey: HeartbeatView.bestKey) == pe.score)
    let end = p.logs.last ?? ""
    check("the log: start, then one line at the end with the score and the timing", p.logs.count == 2 && p.logs[0].hasPrefix("heartbeat: start") &&
          end.contains("discharged") && end.contains("score \(pe.score)") && end.contains("release lag 90 ms"), "\n         \(end)")
    // play again
    let r = Rig(seed: 9); r.startSong(); r.run(until: 12)
    let ended = r.engine.endTime
    r.view.handleTap(x: 400, at: r.start + ended + 0.3)
    let tooSoon = r.engine.phase == .flatline
    r.view.handleTap(x: 400, at: r.start + ended + 1.0)
    check("tap to play again (not in the first 0.8 s, which belong to the last beats)", tooSoon && r.engine.phase == .playing && r.engine.t == 0)
}

// ============================================================ 6. the back button, every tap, the clock
print("\nthe back button, taps, the clock:")
do {
    let r = Rig(seed: 10)
    check("the title screen has no clock at all", !r.view.isTicking)
    r.view.tick()
    check("...not even after a stray tick", !r.view.isTicking && r.engine.phase == .title)
    r.view.handleTap(x: 12, at: r.clock)
    check("a tap on the back button (x < 28) calls onExit, and does not start a song", r.exits == 1 && r.engine.phase == .title && r.touches == 1)
    r.view.handleTap(x: 27.9, at: r.clock)
    r.clock += 0.01; r.start = r.clock
    r.view.handleTap(x: 28, at: r.clock)
    check("27.9 pt is still the back button; 28 pt is the game", r.exits == 2 && r.engine.phase == .playing)
    check("a song runs a 60 fps clock", r.view.isTicking && abs((r.view.tickInterval ?? 0) - 1.0 / 60) < 1e-9)
    r.run(until: 5.5)
    let wasPlaying = r.engine.phase == .playing
    r.view.handleTap(x: 5, at: r.clock)
    check("the back button mid-song: onExit, the song is dropped, the clock stops", wasPlaying && r.exits == 3 && r.engine.phase == .title &&
          !r.view.isTicking && (r.logs.last ?? "").contains("back button"))
    check("onTouch is told about every tap (\(r.touches))", r.touches == 4)
    let n = Rig(seed: 10); n.view.handleTap(x: nil, at: n.clock)
    check("a tap that does not say where it landed counts as a game tap", n.engine.phase == .playing && n.exits == 0)

    let p = Rig(seed: 11); p.startSong()
    p.schedule(p.engine.beats.filter { $0.isNote }.map { $0.time + comp })
    p.run(until: 9)
    let playing = p.engine.phase == .playing && p.view.isTicking
    p.pending = []
    p.view.paused = true
    check("paused mid-song: no timer, back to the title, logged", playing && !p.view.isTicking && p.engine.phase == .title && (p.logs.last ?? "").contains("bar put away"))
    p.view.handleTap(x: 400, at: p.clock)
    check("while paused, taps start nothing", !p.view.isTicking && p.engine.phase == .title)
    p.view.paused = false
    check("unpaused on the title: still no clock", !p.view.isTicking)

    let o = Rig(seed: 12); o.startSong(); o.run(until: 6.5)
    let during = o.view.isTicking
    o.run(until: o.engine.endTime + E.flatlineOutro + 0.1)
    check("the flatline animates for \(E.flatlineOutro) s, then the result is a still picture (no clock)", o.engine.phase == .flatline && during && !o.view.isTicking)
    let ticksAfter = o.ticks
    o.run(until: 30)
    check("...and stays still (no ticks for 20 s)", o.ticks == ticksAfter)
    let q = Rig(seed: 12); q.startSong(); q.run(until: 6.5)
    q.view.paused = true
    check("paused during the flatline: no timer, and the picture is the finished one", !q.view.isTicking && q.engine.sinceEnd >= E.flatlineOutro)
    let d = play(seed: 13, bot: perfectBot)
    check("after the discharge animation: no clock", d.engine.phase == .discharged && !d.view.isTicking)
    d.view.handleTap(x: 10, at: d.clock)
    check("the back button from a result: onExit, and the game is on its title screen for next time", d.exits == 1 && d.engine.phase == .title && !d.view.isTicking)
}

// ============================================================ 7. the haptic cues
print("\nhaptics:")
do {
    let p = play(seed: 14, bot: perfectBot)
    let e = p.engine
    let felt = e.beats.filter { $0.isFelt }
    let beatCues = p.haptics.dropLast()
    check("one cue per beat reaching the line (\(felt.count): count-in and every beat to tap; none on a dropped beat)", beatCues.count == felt.count)
    var worst = 0.0
    for (h, b) in zip(beatCues, felt) { worst = max(worst, h.at - b.time) }
    let late = zip(beatCues, felt).allSatisfy { $0.0.at >= $0.1.time - 1e-9 }
    check("each cue within one frame of its beat", late && worst <= 1.0 / 60 + 1e-9, "(worst \(ms(worst)) after)")
    let firm = beatCues.enumerated().filter { $0.element.firm }.map { felt[$0.offset].time }
    check("firm on the first beat of each tempo, light on the rest", firm == e.sections.map { $0.start }, "(\(firm.count) firm)")
    check("a firm one at the end (discharged)", p.haptics.last?.firm == true && abs((p.haptics.last?.at ?? 0) - e.songEnd) <= 1.0 / 60 + 1e-9)
    let f = Rig(seed: 14); f.startSong(); f.run(until: 9)
    let afterEnd = f.haptics.filter { $0.at > f.engine.endTime - 1e-9 }
    check("a firm one at the flatline, and none after it", f.engine.phase == .flatline && afterEnd.count == 1 && afterEnd[0].firm &&
          afterEnd[0].at - f.engine.endTime <= 1.0 / 60 + 1e-9)
}

// ============================================================ 8. bots: whole songs through the view
print("\nwhole songs (through the view, 60 fps virtual clock):")
func stats(_ rigs: [Rig]) -> (p: Double, g: Double, m: Double, done: Double) {
    var p = 0, g = 0, m = 0, done = 0
    for r in rigs { p += r.engine.perfects; g += r.engine.goods; m += r.engine.misses; done += r.engine.phase == .discharged ? 1 : 0 }
    let n = Double(max(1, p + g + m))
    return (Double(p) / n * 100, Double(g) / n * 100, Double(m) / n * 100, Double(done) / Double(rigs.count) * 100)
}
do {
    let perfect = (1...10).map { play(seed: UInt64(100 + $0), bot: perfectBot) }
    let ps = stats(perfect)
    check("the perfect player: all PERFECT and discharged, 10 songs out of 10 (each with its own arrhythmia)", ps.p == 100 && ps.done == 100)
    let narrow = play(seed: 101, width: 572, bot: perfectBot)
    check("...the same at 572 pt", narrow.engine.perfects == narrow.engine.noteCount && narrow.engine.phase == .discharged)

    let sloppy = (1...40).map { play(seed: UInt64(200 + $0), bot: sloppyBot) }
    let ss = stats(sloppy)
    check("a sloppy player (every tap 120 ms early or late) is mostly GOOD and still gets home", ss.g > 90 && ss.done >= 95,
          String(format: "(%.0f%% perfect, %.0f%% good, %.0f%% miss; %.0f%% discharged)", ss.p, ss.g, ss.m, ss.done))

    let jitter = (1...40).map { play(seed: UInt64(300 + $0), bot: jitterBot) }
    let js = stats(jitter)
    print(String(format: "  info: anywhere within +-120 ms: %.0f%% perfect, %.0f%% good, %.0f%% miss; %.0f%% discharged", js.p, js.g, js.m, js.done))

    let human = (1...150).map { play(seed: UInt64(400 + $0), bot: humanBot) }
    let hs = stats(human)
    check("a careful human on the real bar (lands +-40 ms, lifts 95 +- 25 ms later): mostly PERFECT, nearly always home",
          hs.p > 75 && hs.done >= 90, String(format: "(%.0f%% perfect, %.0f%% good, %.1f%% miss; %.0f%% discharged)", hs.p, hs.g, hs.m, hs.done))
    // the same human if the 90 ms is 40 ms short on her bar (she lifts 135 ms after landing)
    let slow: Bot = { r, _ in r.gauss() * 0.040 + min(0.22, max(0.08, 0.135 + 0.025 * r.gauss())) }
    let hs2 = stats((1...60).map { play(seed: UInt64(600 + $0), bot: slow) })
    print(String(format: "  info: the same human lifting 135 ms after landing (the compensation 45 ms short): %.0f%% perfect, %.0f%% good, %.1f%% miss; %.0f%% discharged",
                 hs2.p, hs2.g, hs2.m, hs2.done))

    // drumming: a tap every 100 ms whatever the beat
    let drum = Rig(seed: 15); drum.startSong()
    drum.schedule(stride(from: 3.0, to: 30, by: 0.1).map { $0 })
    drum.run(until: 32)
    check("drumming (a tap every 100 ms) flatlines within 2 s of the first beat", drum.engine.phase == .flatline && drum.engine.endTime < E.firstNote + 2,
          String(format: "(at %.2f s)", drum.engine.endTime))
}

// ============================================================ 9. rendering: both hosts, the edges, a frame's cost
print("\nrendering:")
func viewPixels(_ v: HeartbeatView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    let w = v.bounds.width
    let (b, bg) = newSheet(Int(w * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: w, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}

/// A song frozen at one moment (perfect taps, except where said).
struct Moment { let name: String; let rig: Rig }
func moment(_ name: String, width: CGFloat = W, seed: UInt64 = 21, best: Int = 12340, at t: Double?, sloppy: Bool = false) -> Moment {
    let r = Rig(width: width, seed: seed, best: best)
    guard let t else { return Moment(name: name, rig: r) }                 // the title screen
    r.startSong()
    var rng = Rng(seed)
    r.schedule(r.engine.beats.filter { $0.isNote }.map { $0.time + (sloppy ? sloppyBot(&rng, $0)! : comp) })
    r.run(until: t)
    return Moment(name: name, rig: r)
}
/// Run a frozen-at-the-end rig to a moment after its end.
func ended(_ name: String, width: CGFloat = W, seed: UInt64 = 21, best: Int, stopTapping: Double?, after: Double) -> Moment {
    let r = Rig(width: width, seed: seed, best: best)
    r.startSong()
    r.schedule(r.engine.beats.filter { b in b.isNote && b.time < (stopTapping ?? .infinity) }.map { $0.time + comp })
    var guardT = 0.0
    while !r.engine.isOver && guardT < 120 { guardT += 0.25; r.run(until: guardT) }
    r.run(until: r.engine.endTime + after)
    return Moment(name: name, rig: r)
}
/// The moment just after the first PERFECT of a given section.
func popMoment(_ name: String, width: CGFloat = W, section: Int, age: Double) -> Moment {
    let r = Rig(width: width, seed: 21, best: 12340)
    r.startSong()
    r.schedule(r.engine.beats.filter { $0.isNote }.map { $0.time + comp })
    let first = r.engine.beats.first { $0.isNote && $0.section == section }!.time
    r.run(until: first + comp + age)
    return Moment(name: name, rig: r)
}

func moments(width w: CGFloat) -> [Moment] {
    let probe = Rig(width: w, seed: 21); probe.startSong()                 // the same song as every moment below (seed 21)
    let sec = probe.engine.sections
    return [
        moment("title screen (best 12,340)", width: w, at: nil),
        moment("count-in: \"3\" as the first count beat reaches the heart", width: w, at: 1.12),
        moment("count-in: \"1\", the first real beats coming", width: w, at: 3.15),
        moment("60 bpm: spikes approaching the line", width: w, at: 6.55),
        popMoment("a PERFECT: the pop, the heart swells, the spike flashes", width: w, section: 1, age: 0.06),
        moment("90 bpm: lub-dub pairs and a dropped beat (the red cross) coming", width: w, at: sec[2].start + 3.1),
        moment("105 bpm, the ARRHYTHMIA tag coming", width: w, at: sec[4].start - 1.6),
        moment("the arrhythmia: amber, no P waves, irregular gaps", width: w, at: sec[4].start + 2.2),
        moment("150 bpm, combo x4, a GOOD (a sloppy player)", width: w, at: sec[6].start + 2.0 + comp + 0.08, sloppy: true),
        ended("flatline: the strip goes flat, beeeep", width: w, best: 12340, stopTapping: 20, after: 0.55),
        ended("flatline: Clear! tap to try again (the still picture)", width: w, best: 12340, stopTapping: 20, after: E.flatlineOutro),
        ended("discharged home: confetti", width: w, best: 0, stopTapping: nil, after: 0.45),
        ended("discharged home, NEW BEST (the still picture)", width: w, best: 0, stopTapping: nil, after: E.dischargeOutro),
    ]
}

let wide = moments(width: W)
let narrowShots = moments(width: HeartbeatView.minimumWidth)
do {
    var worst = 0.0, apart = 999.0
    for m in wide + narrowShots {
        let a = viewPixels(m.rig.view, flipped: false), b = viewPixels(m.rig.view, flipped: true)
        worst = max(worst, meanDiff(a, b))
        let w = m.rig.view.bounds.width
        let (fl, fg) = newSheet(Int(w * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: H * 2); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: w * 2, height: H * 2))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b, fl))
    }
    check("the same pixels on a bottom-up and a top-down host (\(wide.count + narrowShots.count) moments, both widths)", worst < 0.01,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    // framesDrawn counts every draw (the app logs it to prove the view is on the bar)
    let fd = Rig(seed: 30)
    let f0 = fd.view.framesDrawn
    _ = viewPixels(fd.view); _ = viewPixels(fd.view)
    check("framesDrawn counts every draw", fd.view.framesDrawn == f0 + 2)
    // the app may widen the view from 572 to ~988 pt right after it appears: the title follows the new bounds
    let grown = Rig(width: HeartbeatView.minimumWidth, seed: 31, best: 12340)
    _ = viewPixels(grown.view)
    grown.view.setFrameSize(NSSize(width: W, height: H))
    let born = Rig(width: W, seed: 31, best: 12340)
    let dGrow = meanDiff(viewPixels(grown.view), viewPixels(born.view))
    check("widened from 572 to 988 pt on the title screen: the same picture as a view made at 988 pt", dGrow == 0,
          String(format: "(mean difference %.4f)", dGrow))
    // ...and mid-song too: the song goes on, the picture follows
    let mid = Rig(width: HeartbeatView.minimumWidth, seed: 32); mid.startSong()
    mid.schedule(mid.engine.beats.filter { $0.isNote }.map { $0.time + comp })
    mid.run(until: 8)
    mid.view.setFrameSize(NSSize(width: W, height: H))
    mid.run(until: mid.engine.songEnd + 3)
    let twin = Rig(width: W, seed: 32); twin.startSong()
    twin.schedule(twin.engine.beats.filter { $0.isNote }.map { $0.time + comp })
    twin.run(until: mid.engine.songEnd + 3)
    check("widened mid-song: the song carries on to the end, all PERFECT", mid.engine.phase == .discharged && mid.engine.perfects == mid.engine.noteCount &&
          meanDiff(viewPixels(mid.view), viewPixels(twin.view)) == 0)

    // nothing important is cut off at the top: the pop's top row stays black
    var topHits = 0
    for age in stride(from: 0.0, through: 0.45, by: 0.03) {
        let m = popMoment("", section: 1, age: age)
        let px = viewPixels(m.rig.view)
        for x in Int(HeartbeatArt.backWidth * 2)..<Int(110 * 2) {
            let c = px.colorAt(x: x, y: 0)!
            if c.redComponent + c.greenComponent + c.blueComponent > 0.6 { topHits += 1 }
        }
    }
    check("the pop above the line is never cut by the bar's top edge", topHits == 0, "(\(topHits) bright pixels on the top row)")

    // a frame's cost: the busiest moment (150 bpm, many spikes, a pop, the combo)
    let busy = moment("", seed: 21, at: Rig(seed: 21).engine.lastNoteTime - 3 + 0.12)
    let (_, g) = newSheet(Int(W * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let n = 400, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: H) { busy.rig.view.draw(busy.rig.view.bounds) } }
    NSGraphicsContext.restoreGraphicsState()
    let cost = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    print(String(format: "  frame cost: %.2f ms at 2x, 988 pt, the busiest moment -> about %.1f%% of a core at 60 fps, only while a song plays", cost, cost * 60 / 10))
    check("a frame costs under 2 ms", cost < 2)
}

// ============================================================ 10. stills at real size, and a GIF
do {
    // the whole bar at its real pixels (2x), every moment, both widths
    let rowH = Int(H * 2) + 26
    let (rep, g) = newSheet(Int(W * 2) + 40, (wide.count + narrowShots.count) * rowH + 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    var y = CGFloat(rep.pixelsHigh) - 10
    for (title, list) in [("988 pt (her full bar)", wide), ("572 pt (the narrowest it is designed for)", narrowShots)] {
        y -= 22; label(title, 20, y, size: 15)
        for m in list {
            let px = viewPixels(m.rig.view)
            y -= CGFloat(rowH)
            label(m.name, 20, y + H * 2 + 4, size: 12)
            g.cgContext.draw(px.cgImage!, in: CGRect(x: 20, y: y, width: CGFloat(px.pixelsWide), height: CGFloat(px.pixelsHigh)))
        }
        y -= 8
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath)

    // the left end and the numbers, magnified 4x (nearest neighbour) from the real 2x pixels
    let zoom: CGFloat = 4, leftW: CGFloat = 230, panelW: CGFloat = HeartbeatArt.panelWidth + 4
    let zh = Int(H * 2 * zoom) + 26
    let (zr, zg) = newSheet(Int((leftW + panelW) * 2 * zoom) + 60, wide.count * zh + 20)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = zg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: zr.pixelsWide, height: zr.pixelsHigh).fill()
    zg.cgContext.interpolationQuality = .none
    for (i, m) in wide.enumerated() {
        let px = viewPixels(m.rig.view).cgImage!
        let y0 = CGFloat(zr.pixelsHigh) - 10 - CGFloat(i + 1) * CGFloat(zh)
        label(m.name, 20, y0 + H * 2 * zoom + 4, size: 14)
        let left = px.cropping(to: CGRect(x: 0, y: 0, width: leftW * 2, height: H * 2))!
        let right = px.cropping(to: CGRect(x: (W - panelW) * 2, y: 0, width: panelW * 2, height: H * 2))!
        zg.cgContext.draw(left, in: CGRect(x: 20, y: y0, width: leftW * 2 * zoom, height: H * 2 * zoom))
        zg.cgContext.draw(right, in: CGRect(x: 40 + leftW * 2 * zoom, y: y0, width: panelW * 2 * zoom, height: H * 2 * zoom))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(zr, path("zoom"))

    // a whole song (a careful human), 25 fps, real 2x pixels, written frame by frame
    let gifPath = path("song", "gif")
    let r = Rig(seed: 404, best: 12340)
    r.startSong()
    var rng = Rng(404)
    r.schedule(r.engine.beats.filter { $0.isNote }.compactMap { b in humanBot(&rng, b).map { b.time + $0 } })
    let fps = 25.0
    let total = Int(((r.engine.songEnd + E.dischargeOutro + 1.5) * fps).rounded())
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: gifPath) as CFURL, UTType.gif.identifier as CFString, total, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    var frames = 0
    for k in 0..<total {
        r.run(until: Double(k) / fps)
        autoreleasepool {
            let img = viewPixels(r.view).cgImage!
            CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary)
        }
        frames += 1
    }
    CGImageDestinationFinalize(dest)
    print(String(format: "\nGIF: %d frames (%.0f s at %.0f fps), the song ended %@ with %d perfect, %d good, %d miss", frames, Double(frames) / fps, fps,
                 r.engine.phase == .discharged ? "discharged" : "in a flatline", r.engine.perfects, r.engine.goods, r.engine.misses))
}

defaults.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath), -zoom.png and -song.gif")
if failures > 0 { exit(1) }
