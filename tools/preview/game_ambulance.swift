import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// Ambulance Dash, proved offscreen: the view exactly as the app builds it (`AmbulanceView()`) and wired to take taps,
// the rules on a virtual clock (lanes and the swerve, forgiving hit boxes, pickups, deliveries, lives and the blink,
// the ramp, game over, the best score), the same game at any frame rate, the view's clock (no timer on the title
// screen or while paused), taps (‹ vs a swerve) at 988 and 572 pt, the log and the haptics; FAIRNESS: a perfect bot
// (reacting instantly, reading no warning lights) never crashes over many seeds at both widths, with the generator's
// promises checked independently from where things really were; how long a human-like player (~200 ms reaction, the
// ~100 ms release delay) lasts; the view at 60 fps (the same game and picture as at 30: nothing speeds up), and the
// game-over screen settling into stillness (no timer); FULL RESOLUTION: the sky, skyline and street pictures are kept at
// >= 2 px per pt even through a context that reports 1x, match the vectors, and slide by whole pixels (no shimmer);
// both hosts; a frame's cost at 60 fps (also through a layer-backed window); stills of every state at real size at
// both widths, close-ups, and a GIF of a bot's game.
//   bash tools/preview.sh game_ambulance /path/out.png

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

let H: CGFloat = 30
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

func seeded(_ seed: UInt64) -> () -> Double {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
}
struct Rng {
    var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(1e-9, next()), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) }
}

typealias E = AmbulanceEngine
typealias L = AmbulanceLayout

/// A game on a virtual clock with nothing coming by itself (the test places every thing), started at t = 100.
func quiet(width: CGFloat = 988, best: Int = 0) -> E {
    let e = E(width: width, best: best)
    e.random = seeded(1)
    e.autoSpawn = false
    e.tap(at: 100)
    return e
}
/// Runs the clock on in small steps (or until `stop`).
func run(_ e: E, _ seconds: Double, dt: Double = 1.0 / 60, until stop: (() -> Bool)? = nil) {
    let end = e.now + seconds
    while e.now < end - 1e-9 {
        e.advance(to: min(end, e.now + dt))
        if stop?() == true { return }
    }
}

// ============================================================ 1. the view as the app builds it
print("the view as the app builds it (AmbulanceView(), nothing else):")
do {
    let v = AmbulanceView()
    check("AmbulanceView() is wired to take taps (tapViewWiringProblem)", tapViewWiringProblem(v) == nil, "(\(tapViewWiringProblem(v) ?? "no problem"))")
    check("...and as a game (gameWiringProblem)", gameWiringProblem(v) == nil)
    check("a borderless top-down button, 988 x 30 pt, its action its own", v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped
          && !v.isBordered && v.title.isEmpty && v.target === v && v.action != nil && v.wantsLayer)
    check("it starts paused, with no timer and on the title screen", v.paused && v.frameInterval == nil && v.engine.phase == .title)
    let viaFrame = AmbulanceView(frame: NSRect(x: 0, y: 0, width: 572, height: 30))
    check("init(frame:) does the same setup (572 pt)", tapViewWiringProblem(viaFrame) == nil && viaFrame.engine.width == 572)
    // even the plain NSObject init the app must never use ends up in init(frame:) (no other initializer exists)
    let made: AmbulanceView.Type = AmbulanceView.self
    let generic = made.init()
    check("built through its type (as a factory would): wired too", tapViewWiringProblem(generic) == nil && generic.frame.width == 988)
}

// ============================================================ 2. the rules on a virtual clock
print("\nthe rules (virtual clock):")
do {
    let e = E(width: 988); e.random = seeded(3)
    check("a tap on the title screen starts a game, in the lower lane, 3 lives", e.tap(at: 100) == .started && e.phase == .playing
          && e.target == 1 && e.lane(at: 0) == 1 && e.lives == 3 && e.score == 0)
    e.advance(to: 101)
    check("a tap swerves to the other lane", e.tap(at: 101) == .switched && e.target == 0)
    let g0 = e.gameTime
    let mid = e.lane(at: g0 + E.swerve / 2), done = e.lane(at: g0 + E.swerve)
    check("a smooth swerve: half-way at 0.1 s, there at 0.2 s", abs(mid - 0.5) < 0.01 && done < 1e-6,
          String(format: "(%.2f, then %.2f)", mid, done))
    e.tap(at: 101.05)
    let back = e.lane(at: e.gameTime + 0.05)
    check("a second tap mid-swerve turns it back", e.target == 1 && back > e.lane(at: e.gameTime) && e.lane(at: e.gameTime + 0.3) == 1)
}
do {
    // collisions: a parked car ahead in the ambulance's lane, then in the other lane
    for kind in [E.Kind.car, .taxi, .scooter, .pothole, .cart] {
        let a = quiet(); a.debugPlace(kind, lane: 1, x: 200)
        run(a, 3)
        let b = quiet(); b.debugPlace(kind, lane: 0, x: 200)
        run(b, 3)
        check("a \(kind) in her lane costs a life; in the other lane, nothing", a.lives == 2 && a.crashes == 1 && b.lives == 3 && b.dodged == 1)
    }
    // forgiving hit boxes: along the road, the picture may touch by a few points; across, half-way hits neither lane
    let e = quiet()
    let car = e.debugPlace(.car, lane: 0, x: 200)
    let th = e.thing(car)!
    let gt0 = th.enter - E.swerve / 2               // swerve so it is half-way when the car arrives... and keep going
    run(e, gt0 - e.gameTime - 0.001, dt: 1.0 / 240)
    e.tap(at: e.now)                                 // up: half-way at the car's arrival, in the upper lane 0.1 s later
    e.tap(at: e.now + E.swerve / 2)                  // ...no: back down at the half-way point
    run(e, 2)
    check("half-way across, at the car's very arrival, hits neither lane", e.lives == 3, "(lives \(e.lives))")
    let inset = E.Kind.car.inset
    check("hit boxes are smaller than the pictures (3 pt each end of a car, 2.5 of the ambulance)", inset == 3)
    // the car's picture overlaps the ambulance's for a moment before it counts
    let f = quiet(); let id = f.debugPlace(.car, lane: 1, x: 200); let c = f.thing(id)!
    let touch = f.time(c, whenXIs: L.ambulanceX + L.ambulanceLength)
    check("pictures touch some time before the hit boxes do (a clean miss looks close)", c.enter - touch > 0.03,
          String(format: "(%.0f ms)", (c.enter - touch) * 1000))
}
do {
    // the blink: two hazards back to back in her lane cost one life
    let e = quiet()
    e.debugPlace(.car, lane: 1, x: 200)
    e.debugPlace(.pothole, lane: 1, x: 260)
    run(e, 4)
    check("after a crash she blinks for 1.6 s: nothing else can hit her", e.lives == 2 && e.crashes == 1)
    // three crashes and it is over
    var events: [E.Event] = []
    let o = quiet(best: 99999); o.onEvent = { events.append($0) }
    for _ in 0..<3 { o.debugPlace(.car, lane: 1, x: 200); run(o, 2.2, until: { o.phase == .over }) }
    check("the third crash ends the game", o.phase == .over && o.lives == 0 && events.filter { if case .crash = $0 { return true }; return false }.count == 3
          && events.contains(.gameOver(score: o.score, newBest: false)))
    check("each lost heart is marked for its little animation", o.heartLostAt.allSatisfy { $0.isFinite })
    check("taps on the game-over screen are ignored for 0.9 s", o.tap(at: o.overAt + 0.5) == .ignored && o.phase == .over)
    check("...then a tap plays again", o.tap(at: o.overAt + 0.95) == .started && o.phase == .playing && o.lives == 3 && o.score == 0)
}
do {
    // patients: picked up in her lane, left behind in the other
    var events: [E.Event] = []
    let e = quiet(); e.onEvent = { events.append($0) }
    let p = e.debugPlace(.patient, lane: 1, x: 200)
    let q = e.debugPlace(.patient, lane: 0, x: 300)
    run(e, 4)
    check("a patient in her lane hops in: +50, one on board, a light haptic's event", e.thing(p)?.fate != .live && e.onBoard == 1
          && e.bonus == 50 && events.contains(.pickup(points: 50)))
    check("one in the other lane is left waiting (no penalty)", e.thing(q).map { $0.fate == .passed } ?? true && e.onBoard == 1 && e.lives == 3)
    // grabbed even mid-swerve: the band is generous
    let m = quiet()
    let id = m.debugPlace(.patient, lane: 0, x: 200)
    let th = m.thing(id)!
    run(m, th.enter - m.gameTime - E.swerve * 0.45, dt: 1.0 / 240)
    m.tap(at: m.now)
    run(m, 3)
    check("a patient in the lane she is swerving into is grabbed on the way", m.onBoard == 1)
    // three at most
    let full = quiet()
    for i in 0..<4 { full.debugPlace(.patient, lane: 1, x: 150 + CGFloat(i) * 60) }
    run(full, 5)
    check("three on board at most (the fourth waits)", full.onBoard == 3 && full.pickedUp == 3)
    // the hospital: passing its bay in the upper lane delivers everyone
    var ev2: [E.Event] = []
    full.onEvent = { ev2.append($0) }
    full.tap(at: full.now)                                       // to the upper lane
    full.debugPlace(.hospital, lane: 0, x: 200)
    let before = full.bonus
    run(full, 4)
    check("the bay in the upper lane delivers all three: 3 x 100 + 100 for a full load", full.onBoard == 0 && full.saved == 3
          && full.bonus - before == 400 && ev2.contains(.delivered(patients: 3, points: 400)))
    let miss = quiet()
    miss.debugPlace(.patient, lane: 1, x: 150); run(miss, 2)
    miss.debugPlace(.hospital, lane: 0, x: 200); run(miss, 4)
    check("in the lower lane she drives past the bay: they stay on board for the next one", miss.onBoard == 1 && miss.saved == 0)
}
do {
    // the ramp
    let speeds = stride(from: 0.0, through: 200, by: 5).map { E.speed(at: $0) }
    check("faster and faster: 140 pt/s at first, 360 at full speed (from ~2 minutes)", zip(speeds, speeds.dropFirst()).allSatisfy { $0 <= $1 }
          && speeds.first == 140 && E.speed(at: 120) == 360 && E.speed(at: 100) < 360,
          String(format: "(%.0f at 30 s, %.0f at 60 s, %.0f at 90 s)", E.speed(at: 30), E.speed(at: 60), E.speed(at: 90)))
    let d1 = E.distance(at: 50), d2 = (0..<5000).reduce(0.0) { $0 + E.speed(at: (Double($1) + 0.5) * 0.01) * 0.01 }
    check("the distance is the speed's integral", abs(d1 - d2) < 0.01, String(format: "(%.2f vs %.2f)", d1, d2))
    check("hazards come closer together (1.45 s -> 0.5 s) and the weave tightens (0.9 s -> 0.42 s), over two minutes",
          E.interval(at: 0) == 1.45 && abs(E.interval(at: 120) - 0.5) < 1e-9 && E.gap(at: 0) == 0.9 && abs(E.gap(at: 200) - 0.42) < 1e-9)
}
do {
    // the best score
    var saved: [Int] = []
    let e = quiet(best: 10); e.onBest = { saved.append($0) }
    run(e, 5)
    for _ in 0..<3 { e.debugPlace(.car, lane: 1, x: 200); run(e, 2.2) }
    check("beating the best: NEW BEST, saved once", e.phase == .over && e.newBest && e.best == e.score && saved == [e.score], "(score \(e.score))")
    let w = quiet(best: 99999); w.onBest = { saved.append($0) }
    for _ in 0..<3 { w.debugPlace(.car, lane: 1, x: 200); run(w, 2.2) }
    check("a worse game does not touch it", !w.newBest && w.best == 99999 && saved.count == 1)
    var s3: [Int] = []
    let a = quiet(best: 0); a.onBest = { s3.append($0) }
    run(a, 3); a.abandon()
    check("leaving mid-game keeps a best she earned (and goes back to the title)", a.phase == .title && s3.count == 1 && a.best > 0)
}
do {
    // the same game whatever the frame rate: a fixed list of taps, the clock advanced at 60 fps, ~3 fps, in 2.5 s jumps
    func play(dt: Double) -> [String] {
        let e = E(width: 988); e.random = seeded(77)
        var log: [String] = []
        e.onEvent = { ev in log.append(String(format: "%.6f ", e.simTime) + "\(ev)") }
        e.tap(at: 100)
        var taps = stride(from: 100.6, to: 400, by: 0.83).map { $0 }
        var t = 100.0
        while e.phase == .playing && t < 400 {
            let next = t + dt
            while let k = taps.first, k <= next, e.phase == .playing { e.tap(at: k); taps.removeFirst() }
            e.advance(to: next)
            t = next
        }
        log.append("over \(e.phase == .over) score \(e.score) things \(e.things.count)")
        return log
    }
    let a = play(dt: 1.0 / 60), b = play(dt: 0.37), c = play(dt: 2.5)
    check("the same game at 60 fps, at ~3 fps and in 2.5 s jumps", a == b && b == c, "(\(a.count - 1) events at the same moments; \(a.last!))")
}

// ============================================================ 3. the view: its clock, taps, log, haptics, best score
print("\nthe view:")
let suite = "ca.loulou.ambulance.preview"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
final class Rig {
    var clock: CFTimeInterval = 1000
    let view: AmbulanceView
    var logs: [String] = []
    var haptics: [Bool] = []
    var touches = 0
    var exits = 0
    init(width: CGFloat = 988, seed: UInt64 = 21) {
        view = AmbulanceView()
        view.setFrameSize(NSSize(width: width, height: 30))
        view.defaults = defaults
        view.log = { [unowned self] in self.logs.append($0) }
        view.now = { [unowned self] in self.clock }
        view.engine.random = seeded(seed)
        view.onHaptic = { [unowned self] in self.haptics.append($0) }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onExit = { [unowned self] in self.exits += 1 }
    }
    func run(_ seconds: Double, fps: Double = 60, until stop: ((AmbulanceView) -> Bool)? = nil, each: ((AmbulanceView) -> Void)? = nil) {
        let end = clock + seconds
        while clock < end {
            clock += 1 / fps; view.tick(); each?(view)
            if stop?(view) == true { return }
        }
    }
}
do {
    let r = Rig()
    let v = r.view
    v.paused = false
    check("on the title screen: no timer at all", v.engine.phase == .title && v.frameInterval == nil)
    v.handleTap(at: 400)
    check("the first tap starts a game: 60 fps", v.engine.phase == .playing && v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } == true)
    // drive into everything: every pickup is a light haptic, every crash a firm one
    r.run(120, until: { $0.engine.phase == .over })
    let firm = r.haptics.filter { $0 }.count, light = r.haptics.filter { !$0 }.count
    check("a crash is a firm haptic (3 of them), a pickup a light one", firm == 3 && light == v.engine.pickedUp,
          "(\(firm) firm, \(light) light; \(v.engine.pickedUp) picked up)")
    check("the game ended (she never swerved)", v.engine.phase == .over)
    let overInterval = v.frameInterval
    r.run(2.5)
    let pulsing = v.frameInterval
    r.run(AmbulanceArt.overSettles)
    check("game over: 60 fps while it coasts to a stop and the hint pulses, then it holds still: no timer at all",
          [overInterval, pulsing].allSatisfy { $0.map { abs($0 - 1.0 / 60) < 1e-9 } == true } && v.frameInterval == nil,
          "(\(String(describing: overInterval)), at 2.5 s \(String(describing: pulsing)), then \(String(describing: v.frameInterval)))")
    check("the log: the start and the end (time and score), nothing per frame", r.logs.count == 2 && r.logs[0].hasPrefix("ambulance: start at 988 pt")
          && r.logs[1].hasPrefix("ambulance: game over at") && r.logs[1].contains("score \(v.engine.score)"), "\(r.logs)")
    let best = defaults.integer(forKey: AmbulanceView.bestKey)
    check("the best score is saved under game.ambulance.best", best == v.engine.score && best > 0, "(\(best))")
    v.paused = true
    check("paused: no timer at all, back to the title", v.frameInterval == nil && v.engine.phase == .title)
    let drawn = v.framesDrawn
    r.run(5)
    check("paused: ticks change nothing", v.frameInterval == nil && v.framesDrawn == drawn)
    v.handleTap(at: 500)
    check("paused: a tap does not start a game", v.engine.phase == .title && v.frameInterval == nil)
    v.paused = false
    check("back on screen: the title, still no timer", v.engine.phase == .title && v.frameInterval == nil)
    v.handleTap(at: 400); r.run(1)
    v.paused = true
    check("leaving mid-game: paused, no timer, back to the title, logged", v.frameInterval == nil && v.engine.phase == .title
          && r.logs.last?.hasPrefix("ambulance: left mid-game") == true)
    check("every tap told the app (its idle clock)", r.touches == 3, "(\(r.touches))")
    let r2 = Rig()
    check("a new view reads the saved best", r2.view.engine.best == best)
}
do {
    // taps: the first 28 pt are the ‹ (at any time, never a swerve); anywhere else swerves. At both widths.
    for w in [988, 572] as [CGFloat] {
        let r = Rig(width: w)
        let v = r.view
        v.paused = false
        v.handleTap(at: 0); v.handleTap(at: 27.9)
        let titleOK = r.exits == 2 && v.engine.phase == .title
        v.handleTap(at: 28)
        let started = v.engine.phase == .playing
        r.run(0.5)
        var swerves = 0
        for x in [28.0, 40, w / 2, w - 1] as [CGFloat] { let t = v.engine.target; v.handleTap(at: x); if v.engine.target != t { swerves += 1 }; r.run(0.3) }
        let t0 = v.engine.target
        v.handleTap(at: nil)
        let nilSwerves = v.engine.target != t0
        r.run(0.3)
        let t1 = v.engine.target
        v.handleTap(at: 14)
        check("at \(Int(w)) pt: x 0 and 27.9 are the ‹; 28, 40, the middle and the end swerve; no position swerves; the ‹ mid-game exits",
              titleOK && started && swerves == 4 && nilSwerves && r.exits == 3 && v.engine.target == t1
              && r.logs.last?.hasPrefix("ambulance: back mid-game") == true)
    }
}

do {
    // 60 fps changes nothing but smoothness: the view driven at 60 and at 30 fps, the same taps at the same moments, is
    // the same game and, at the same moment, the same picture (every position comes from the clock, not from frames)
    func drive(fps: Double) -> AmbulanceView {
        let r = Rig(seed: 8)
        let v = r.view
        v.paused = false
        v.handleTap(at: 400)
        let start = r.clock
        var t = start
        for k in 1...40 {
            let tapAt = start + Double(k) * 0.9 + 0.05
            while t + 1 / fps < tapAt { t += 1 / fps; r.clock = t; v.tick() }
            r.clock = tapAt; t = tapAt
            v.handleTap(at: 500)
        }
        r.clock = start + 37.3; v.tick()
        return v
    }
    func pixels(_ v: AmbulanceView) -> NSBitmapImageRep {
        let (rep, g) = newSheet(Int(v.bounds.width * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    let a = drive(fps: 60), b = drive(fps: 30)
    let same = a.engine.score == b.engine.score && a.engine.lives == b.engine.lives && a.engine.phase == b.engine.phase
        && a.engine.things.map { $0.id } == b.engine.things.map { $0.id }
    let d = meanDiff(pixels(a), pixels(b))
    check("the view at 60 fps and at 30 fps: the same game and, 37 s in, the same picture (nothing speeds up)", same && d < 0.01,
          String(format: "(score %d vs %d, %d vs %d lives, picture difference %.4f / 255)", a.engine.score, b.engine.score, a.engine.lives, b.engine.lives, d))
}
do {
    // the game-over screen settles: once its clock stops the picture is still (so no timer is needed), the hint to play
    // again stays lit, and a tap there plays again at 60 fps
    let r = Rig(seed: 21)
    let v = r.view
    v.paused = false
    v.handleTap(at: 400)
    r.run(120, until: { $0.engine.phase == .over })
    r.run(AmbulanceArt.overSettles + 0.05)
    func pixels() -> NSBitmapImageRep {
        let (rep, g) = newSheet(Int(v.bounds.width * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    let settled = pixels()
    r.clock += 30; v.tick()
    let later = pixels()
    let d = meanDiff(settled, later)
    check("a settled game-over screen is still: 30 s later the same picture, and no timer", v.frameInterval == nil && d < 0.01,
          String(format: "(difference %.4f / 255)", d))
    v.handleTap(at: 500)
    check("...and a tap there plays again, at 60 fps", v.engine.phase == .playing && v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } == true)
}

// ============================================================ 4. bots: fairness and difficulty
/// A player. `reaction`: how long until she knows about something new (a thing coming on screen, a scooter starting to
/// cut across, a taxi braking); the warning lights are ignored (a stricter test). `release`: the delay between deciding
/// and the tap landing (the bar sends it when the finger lifts). `noise`: timing error. `lapse`: the chance of noticing
/// a hazard only at the last moment.
struct Player {
    /// A reactive player: everything she acts on is this far in the past (she sees the car in the other lane clear, then
    /// reacts). 0: she anticipates what she has already seen.
    var lag = 0.0
    var reaction = 0.0, reactionSD = 0.0
    var releaseLo = 0.0, releaseHi = 0.0
    var noise = 0.0
    var lapse = 0.0
    var collect = false
    static let perfect = Player()
    static let perfectCollector = Player(collect: true)
    /// Anticipates: new things (a car coming on screen, a scooter starting across, a taxi braking) reach her 200 ms late,
    /// what she has already seen she times well.
    static let practised = Player(reaction: 0.2, reactionSD: 0.05, releaseLo: 0.05, releaseHi: 0.15, noise: 0.06, lapse: 0.03, collect: true)
    /// Reacts: 200 ms behind on everything, even a gap she saw coming, then the release delay.
    static let human = Player(lag: 0.2, releaseLo: 0.05, releaseHi: 0.15, noise: 0.04, lapse: 0.02, collect: true)
}
struct GameResult {
    var seconds = 0.0, score = 0, crashes = 0, picked = 0, saved = 0, dodged = 0
    var killers: [E.Kind] = []
}
/// Where a hazard really overlapped the ambulance (from its drawn position each step) and in which lane.
struct Pass { var first: Double; var last: Double; var lane: Set<Int> }

final class Session {
    let e: E
    let p: Player
    var rng: Rng
    var noticed: [Int: Double] = [:]        // when she knows about each thing
    var pending: [Double] = []              // taps on their way (land at these times)
    var seen: [Int: E.Thing] = [:]
    var passes: [Int: Pass] = [:]
    var result = GameResult()
    var lastTarget: Int
    let record: Bool
    let lag: Double

    var guessed: [Int: (Double, Double)] = [:]   // a taxi's pass as predicted before she saw it brake

    init(seed: UInt64, width: CGFloat, player: Player, record: Bool = false, engine: E? = nil) {
        e = engine ?? E(width: width)
        if engine == nil { e.random = seeded(seed) }
        p = player
        rng = Rng(s: seed &* 7919 &+ 17)
        self.record = record
        lag = player.lag > 0 ? max(0.12, player.lag + rng.gauss() * 0.03) : 0
        e.tap(at: 50)
        lastTarget = e.target
        e.onEvent = { [unowned self] ev in
            if case .crash = ev, let hit = self.e.things.filter({ $0.fate == .hit }).max(by: { $0.resolvedAt < $1.resolvedAt }) {
                self.result.killers.append(hit.kind)
            }
        }
    }

    var t: Double { e.gameTime }

    /// She knows about it once it is on screen plus her reaction (a lapse: only just before it arrives).
    func knows(_ th: E.Thing, at t: Double) -> Bool {
        if let n = noticed[th.id] { return t >= n }
        let shown = e.time(th, whenXIs: e.width - 2)
        var n = shown + max(0, p.reaction + rng.gauss() * p.reactionSD)
        if th.kind.isHazard && rng.next() < p.lapse * (0.5 + E.difficulty(at: t)) {
            n = max(n, th.enter - (0.15 + 0.3 * rng.next()))
        }
        noticed[th.id] = n
        return t >= n
    }

    /// What she believes about a hazard: when it meets and leaves the ambulance, and in which lane.
    func belief(_ th: E.Thing, at t: Double) -> (enter: Double, leave: Double, lane: Int) {
        let sawStop = !th.stopAt.isFinite || t >= th.stopAt + p.reaction
        var (a, b) = (th.enter, th.leave)
        if !sawStop {
            if let g = guessed[th.id] { (a, b) = g } else { (a, b) = e.occupancy(th, knowingStop: false); guessed[th.id] = (a, b) }
        }
        let lane = th.changes && t >= th.changeAt + p.reaction ? th.lane1 : th.lane0
        return (a, b, lane)
    }

    /// The policy: be in the lane away from the next hazard; on the way, grab a patient (or deliver) if there is time.
    func desired(at t: Double) -> Int? {
        var hazards: [(enter: Double, leave: Double, lane: Int)] = []
        // (a hazard that has really passed by now still counts until she sees it pass: `t` may be in her past)
        for th in e.things where th.kind.isHazard && th.fate != .hit && knows(th, at: t) {
            let b = belief(th, at: t)
            if b.leave > t - 0.02 { hazards.append(b) }
        }
        hazards.sort { $0.enter < $1.enter }
        let h1 = hazards.first
        var want = h1.map { 1 - $0.lane }
        if p.collect {
            var goals: [(enter: Double, leave: Double, lane: Int)] = []
            for th in e.things where th.fate == .live && knows(th, at: t) {
                if th.kind == .patient && e.onBoard < E.capacity && th.leave > t { goals.append((th.enter, th.leave, th.lane0)) }
                if th.kind == .hospital && e.onBoard > 0 && th.leave > t { goals.append((th.enter, th.leave, 0)) }
            }
            if let g = goals.min(by: { $0.enter < $1.enter }) {
                let before = h1.map { g.enter < $0.enter } ?? true
                if before && (want == nil || want == g.lane || g.enter + 0.35 + p.releaseHi + p.noise * 2 < h1!.enter) { want = g.lane }
            }
        }
        // only once the lane she would swerve into is clear for the swerve
        if let w = want, w != e.target {
            for h in hazards where h.lane == w && h.enter < t + 0.13 && h.leave > t - 0.01 { return nil }
        }
        return want
    }

    func step(dt: Double) {
        let next = e.now + dt
        while let k = pending.first, k <= next { e.tap(at: k); pending.removeFirst() }
        e.advance(to: next)
        guard e.phase == .playing else { return }
        let t = self.t
        if record {
            for th in e.things { seen[th.id] = th }
            // where every hazard really is: does it overlap the ambulance's hit box now, and in which lane?
            let aL = L.ambulanceX + 2.5, aR = L.ambulanceX + L.ambulanceLength - 2.5
            for th in e.things where th.kind.isHazard && th.fate != .hit {
                let x = e.x(th, at: t)
                if x + th.kind.inset < aR && x + th.length - th.kind.inset > aL {
                    let lat = E.lateral(th, at: t)
                    let lanes: Set<Int> = lat == 0 ? [0] : lat == 1 ? [1] : [0, 1]
                    if var ps = passes[th.id] { ps.last = t; ps.lane.formUnion(lanes); passes[th.id] = ps }
                    else { passes[th.id] = Pass(first: t, last: t, lane: lanes) }
                }
            }
        }
        // the target she is heading for, counting taps already on their way
        let heading = pending.count % 2 == 0 ? e.target : 1 - e.target
        if let w = desired(at: t - lag), w != heading, pending.isEmpty {
            let land = e.now + p.releaseLo + rng.next() * (p.releaseHi - p.releaseLo) + rng.gauss() * p.noise
            pending.append(max(e.now + 0.001, land))
        }
    }

    func play(seconds: Double, dt: Double = 1.0 / 60, frame: ((E) -> Void)? = nil) -> GameResult {
        while e.phase == .playing && e.gameTime < seconds { step(dt: dt); frame?(e) }
        result.seconds = e.gameTime; result.score = e.score; result.crashes = e.crashes
        result.picked = e.pickedUp; result.saved = e.saved; result.dodged = e.dodged
        return result
    }
}

print("\nfairness: a PERFECT player (instant, no release delay, ignores every warning light) over many generated roads:")
var promiseBreaks: [String] = []
var weaveCount = 0, closestWeave = 9.0, surprises = (scooters: 0, taxis: 0), leastLead = (scooter: 9.0, taxi: 9.0)
for (w, seeds, player, name) in [(988, 40, Player.perfect, "dodging only"), (572, 40, Player.perfect, "dodging only"),
                                 (988, 20, Player.perfectCollector, "also picking up and delivering"),
                                 (572, 20, Player.perfectCollector, "also picking up and delivering")] as [(CGFloat, Int, Player, String)] {
    var crashed = 0, first = "", picked = 0, saved = 0
    for s in 1...seeds {
        let sess = Session(seed: UInt64(s * 13 + Int(w)), width: w, player: player, record: true)
        let r = sess.play(seconds: 240)
        picked += r.picked; saved += r.saved
        if r.crashes > 0 { crashed += 1; if first.isEmpty { first = "seed \(s): \(r.crashes) crash(es), first a \(r.killers.first.map { "\($0)" } ?? "?") at \(String(format: "%.1f", r.seconds)) s" } }
        // the generator's promises, checked from where things really were (not from its own sums)
        let ps = sess.passes.sorted { $0.value.first < $1.value.first }
        for (id, a) in ps where a.lane.count > 1 { promiseBreaks.append("hazard \(id) passed her mid-lane-change") }
        for i in 0..<ps.count {
            for j in (i + 1)..<ps.count {
                let a = ps[i].value, b = ps[j].value
                guard b.first < a.last + 1.0 else { break }
                if a.lane.isDisjoint(with: b.lane) {
                    let sep = b.first - a.last
                    weaveCount += 1
                    closestWeave = min(closestWeave, sep)
                    if sep < 0.42 - 2.0 / 60 { promiseBreaks.append(String(format: "seed %d: two lanes only %.2f s apart", s, sep)) }
                }
            }
        }
        for th in sess.seen.values {
            if th.kind == .scooter && th.changes {
                surprises.scooters += 1
                leastLead.scooter = min(leastLead.scooter, th.enter - (th.changeAt + E.scooterChange))
                if sess.e.x(th, at: th.changeAt - E.scooterTelegraph) > w - th.length + 1 { promiseBreaks.append("a scooter's arrow blinked off screen") }
            }
            if th.kind == .taxi && th.stopAt.isFinite {
                surprises.taxis += 1
                leastLead.taxi = min(leastLead.taxi, th.enter - th.stopAt)
                if sess.e.x(th, at: th.stopAt - E.taxiTelegraph) > w - th.length + 1 { promiseBreaks.append("a taxi's hazard lights blinked off screen") }
            }
        }
    }
    check("at \(Int(w)) pt, \(name): \(seeds) roads of 240 s, never a crash", crashed == 0,
          "(\(crashed) crashed\(first.isEmpty ? "" : "; " + first)\(player.collect ? "; \(picked) picked up, \(saved) saved" : ""))")
}
check("measured from the drawn positions: hazards in different lanes always pass her >= 0.42 s apart, none mid-lane-change",
      promiseBreaks.isEmpty, String(format: "(%d weaves, the tightest %.2f s%@)", weaveCount, closestWeave, promiseBreaks.first.map { "; " + $0 } ?? ""))
check("every scooter that cuts across finishes >= 1 s before it reaches her, its arrow blinking on screen first",
      surprises.scooters > 50 && leastLead.scooter >= 1.0 - 1e-6, String(format: "(%d lane changes, least lead %.2f s)", surprises.scooters, leastLead.scooter))
check("every taxi that stops dead leaves >= 1.2 s, its hazard lights blinking on screen first",
      surprises.taxis > 30 && leastLead.taxi >= 1.2 - 1e-6, String(format: "(%d stops, least lead %.2f s)", surprises.taxis, leastLead.taxi))

print("\ndifficulty: a human-like player who REACTS (200 +- 30 ms behind on everything, the tap lands 50-150 ms after she")
print("  decides, +-40 ms, 2-4% of hazards noticed only at the last moment, goes for patients), and a PRACTISED one who")
print("  anticipates what she has seen (new things reach her 200 ms late, +-60 ms, 3-6% noticed late):")
var reactiveMedian = 0.0
for (w, n, who, name) in [(988, 200, Player.human, "reacts"), (572, 100, Player.human, "reacts"), (988, 100, Player.practised, "practised")] as [(CGFloat, Int, Player, String)] {
    var res: [GameResult] = []
    for s in 1...n { res.append(Session(seed: UInt64(5000 + s), width: w, player: who).play(seconds: 420)) }
    let lengths = res.map { $0.seconds }.sorted(), scores = res.map { $0.score }.sorted()
    func alive(_ s: Double) -> Double { Double(lengths.filter { $0 >= s }.count) / Double(lengths.count) * 100 }
    var killers: [E.Kind: Int] = [:]
    for r in res { for k in r.killers { killers[k, default: 0] += 1 } }
    let kill = killers.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
    print(String(format: "  %@ at %d pt, %d games of up to 7 min: still driving after 30 s: %.0f%%   60 s: %.0f%%   120 s: %.0f%%   180 s: %.0f%%   300 s: %.0f%%",
                 name as NSString, Int(w), n, alive(30), alive(60), alive(120), alive(180), alive(300)))
    print(String(format: "    median game %.0f s (score %d); 10%% are over by %.0f s, the best 10%% last %.0f s+ (score %d+); per game %.1f picked up, %.1f saved",
                 lengths[n / 2], scores[n / 2], lengths[n / 10], lengths[n * 9 / 10], scores[n * 9 / 10],
                 Double(res.map { $0.picked }.reduce(0, +)) / Double(n), Double(res.map { $0.saved }.reduce(0, +)) / Double(n)))
    print("    what ended her lives: \(kill)")
    if name == "reacts" {
        if w == 988 { reactiveMedian = lengths[n / 2] }
        check("at \(Int(w)) pt the start is gentle: at least 85% are still driving after 30 s", alive(30) >= 85, String(format: "(%.0f%%)", alive(30)))
        check("at \(Int(w)) pt it gets hard: fewer than 35% last five minutes", alive(300) < 35, String(format: "(%.0f%%)", alive(300)))
        check("at \(Int(w)) pt the median game lasts 1-4 minutes", lengths[n / 2] >= 60 && lengths[n / 2] <= 240, String(format: "(%.0f s)", lengths[n / 2]))
    } else {
        check("practice pays: anticipating, she lasts longer", lengths[n / 2] > reactiveMedian, String(format: "(median %.0f s vs %.0f s)", lengths[n / 2], reactiveMedian))
    }
}

// ============================================================ 5. both hosts, a frame's cost
print("\nhosts and cost:")
func render(_ e: E, width W: CGFloat, scale s: CGFloat = 2) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(W * s), Int(H * s))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: s, height: H) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        AmbulanceArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
/// Draws an engine the way AmbulanceView.draw does (flipping a bottom-up host itself).
final class Probe: NSView {
    let engine: E
    init(frame: NSRect, engine: E) { self.engine = engine; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        guard let host = NSGraphicsContext.current else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !host.isFlipped {
            let cg = host.cgContext
            cg.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            cg.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        AmbulanceArt.draw(engine, in: bounds)
    }
}
func viewPixels(_ v: NSView, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}

// ---- the stills' scenes, staged on a virtual clock
struct Scene { let name: String; let make: (CGFloat) -> E }
/// A scene with things placed at fractions of the road ahead (so it reads at any width).
func staged(_ w: CGFloat, lane: Int = 1, at gameT: Double = 40, best: Int = 900, _ build: (E, (CGFloat) -> CGFloat) -> Void) -> E {
    let e = E(width: w, best: best)
    e.random = seeded(2); e.autoSpawn = false
    e.tap(at: 100 - gameT)
    e.advance(to: 100)
    if lane != e.target { e.tap(at: 100); e.advance(to: 100.3) }
    let ahead = { (f: CGFloat) -> CGFloat in L.ambulanceX + L.ambulanceLength + 20 + f * (w - L.ambulanceX - L.ambulanceLength - 40) }
    build(e, ahead)
    return e
}
let scenes: [Scene] = [
    Scene(name: "title screen, first time (no best yet)") { w in E(width: w) },
    Scene(name: "title screen with a best score") { w in E(width: w, best: 2480) },
    Scene(name: "the start: Yalla!, the first patient waiting in her lane, the first car far ahead") { w in
        let e = E(width: w); e.random = seeded(9); e.tap(at: 100); e.advance(to: 100.7); return e
    },
    Scene(name: "traffic: cars both lanes, a ka'ak cart, a pothole with its cone, a patient on the far pavement") { w in
        staged(w) { e, a in
            e.debugPlace(.car, lane: 0, x: a(0.02), speed: 50)
            e.debugPlace(.patient, lane: 0, x: a(0.30))
            e.debugPlace(.cart, lane: 1, x: a(0.40))
            e.debugPlace(.pothole, lane: 0, x: a(0.62))
            e.debugPlace(.car, lane: 1, x: a(0.85), speed: 60)
            e.advance(to: 100.05)
        }
    },
    Scene(name: "a delivery scooter about to cut across (its arrow blinks), a service taxi pulling over (service?)") { w in
        staged(w) { e, a in
            e.debugPlace(.scooter, lane: 1, x: a(0.18), speed: 60, changeAt: 0.5)
            e.debugPlace(.taxi, lane: 0, x: a(0.55), speed: 50, stopAt: 0.45)
            e.advance(to: 100.1)
        }
    },
    Scene(name: "swerving up between a car and a cart (the lean), two patients on board") { w in
        staged(w) { e, a in
            e.debugPlace(.patient, lane: 1, x: L.ambulanceX + 8); e.debugPlace(.patient, lane: 1, x: L.ambulanceX + 70)
            e.advance(to: 100.8)
            e.debugPlace(.car, lane: 1, x: L.ambulanceX + 50, speed: 20)
            e.debugPlace(.cart, lane: 0, x: a(0.5))
            e.tap(at: 100.8); e.advance(to: 100.92)
        }
    },
    Scene(name: "a pickup: the patient hops in, +50, the ambulance bounces") { w in
        staged(w) { e, a in
            e.debugPlace(.patient, lane: 1, x: L.ambulanceX + 30)
            e.debugPlace(.car, lane: 0, x: a(0.3), speed: 40)
            e.advance(to: 100.2)
        }
    },
    Scene(name: "the hospital: its bay glows in the upper lane while she has patients on board") { w in
        staged(w, lane: 0) { e, a in
            for i in 0..<3 { e.debugPlace(.patient, lane: 0, x: L.ambulanceX + 6 + CGFloat(i) * 2) }
            e.advance(to: 100.5)
            e.debugPlace(.hospital, lane: 0, x: a(0.22))
            e.debugPlace(.car, lane: 1, x: a(0.6), speed: 40)
            e.advance(to: 100.55)
        }
    },
    Scene(name: "...delivered: Aywa! +400 (three on board: a full load)") { w in
        staged(w, lane: 0) { e, a in
            for i in 0..<3 { e.debugPlace(.patient, lane: 0, x: L.ambulanceX + 6 + CGFloat(i) * 2) }
            e.advance(to: 100.5)
            e.debugPlace(.hospital, lane: 0, x: L.ambulanceX + 60)
            e.advance(to: 100.5 + 0.35)
            e.advance(to: e.now + 0.25)
        }
    },
    Scene(name: "a crash: Yiii!, stars, the car knocked aside, a heart breaks, she blinks") { w in
        staged(w) { e, a in
            e.debugPlace(.car, lane: 1, x: L.ambulanceX + 40, speed: 30)
            e.debugPlace(.scooter, lane: 0, x: a(0.4), speed: 60)
            e.advance(to: 100.62)
        }
    },
    Scene(name: "game over (no new best)") { w in
        let e = staged(w, best: 99999) { e, a in
            for k in 0..<3 { e.debugPlace(.car, lane: 1, x: L.ambulanceX + 40, speed: 30); e.advance(to: e.now + 2.2); _ = k }
        }
        e.advance(to: e.now + 2.0)
        return e
    },
    Scene(name: "NEW BEST! (sparkles, confetti), tap to play again") { w in
        let e = staged(w, best: 100) { e, a in
            for k in 0..<3 { e.debugPlace(.car, lane: 1, x: L.ambulanceX + 40, speed: 30); e.advance(to: e.now + 2.2); _ = k }
        }
        e.advance(to: e.overAt + 1.1)
        return e
    },
]

do {
    var worst = 0.0, apart = 999.0
    for w in [988, 572] as [CGFloat] {
        for s in scenes {
            let probe = Probe(frame: NSRect(x: 0, y: 0, width: w, height: H), engine: s.make(w))
            let a = viewPixels(probe, flipped: false), b = viewPixels(probe, flipped: true)
            worst = max(worst, meanDiff(a, b))
            let (fl, fg) = newSheet(a.pixelsWide, a.pixelsHigh)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
            fg.cgContext.translateBy(x: 0, y: CGFloat(a.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
            fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: a.pixelsWide, height: a.pixelsHigh))
            NSGraphicsContext.restoreGraphicsState()
            apart = min(apart, meanDiff(b, fl))
        }
    }
    check("every scene at both widths: the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
    // and the real view (its own draw) through both hosts, mid-game
    let r = Rig(seed: 4); r.view.paused = false; r.view.handleTap(at: 500)
    r.run(14)
    let d = meanDiff(viewPixels(r.view, flipped: false), viewPixels(r.view, flipped: true))
    check("the view itself, mid-game: identical on both hosts", d < 0.5, String(format: "(%.4f / 255)", d))
}
do {
    // the top edge: nothing she can meet pokes above the bar (the cart's parasol and the scooter's arrow are the tallest)
    var top = CGFloat.infinity
    for s in scenes.dropFirst(2) {
        let e = s.make(988)
        let (rep, g) = newSheet(988 * 2, Int((H + 20) * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H + 20) {
            NSGraphicsContext.current!.cgContext.translateBy(x: 0, y: 20)
            AmbulanceArt.drawRoad(e, t: e.displayTime, popups: false)
        }
        NSGraphicsContext.restoreGraphicsState()
        let data = rep.bitmapData!
        rows: for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 60 { top = min(top, CGFloat(y) / 2 - 20); break rows }
        }
    }
    check("everything on the road stays under the bar's top edge", top >= 0, String(format: "(highest pixel %.1f pt from the top)", top))
    // and the words that pop up (Yalla!, +50, Aywa!, Yiii!) stay inside the bar in either lane
    var hi = CGFloat.infinity, lo = -CGFloat.infinity
    for lane in [0, 1] as [CGFloat] {
        for kind in [E.Popup.Kind.yalla, .pickup(50), .delivery(patients: 3, points: 400), .crash] {
            for a in stride(from: 0.0, to: 1.3, by: 0.05) {
                let (rep, g) = newSheet(400 * 2, Int((H + 40) * 2))
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
                drawTopDown(g, origin: .zero, scale: 2, height: H + 40) {
                    NSGraphicsContext.current!.cgContext.translateBy(x: 0, y: 20)
                    AmbulanceArt.drawPopup(E.Popup(kind: kind, at: 0, lane: lane), t: a, confetti: false)
                }
                NSGraphicsContext.restoreGraphicsState()
                let data = rep.bitmapData!
                for y in 0..<rep.pixelsHigh {
                    for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 60 {
                        hi = min(hi, CGFloat(y) / 2 - 20); lo = max(lo, CGFloat(y) / 2 - 20); break
                    }
                }
            }
        }
    }
    check("the words that pop up stay inside the bar in both lanes", hi >= 0 && lo <= H, String(format: "(%.1f ... %.1f pt)", hi, lo))
}
print("\nfull resolution (the sky, the skyline and the street are pictures drawn once, then slid):")
/// Renders the whole bar into a bitmap of `scale` pixels per point (the context reports exactly that scale).
func renderAt(_ e: E, width W: CGFloat, scale s: CGFloat) -> (NSBitmapImageRep, CGFloat) {
    let (rep, g) = newSheet(Int((W * s).rounded()), Int((H * s).rounded()))
    var reported: CGFloat = 0
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: s, height: H) {
        reported = abs(NSGraphicsContext.current!.cgContext.userSpaceToDeviceSpaceTransform.a)
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        AmbulanceArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H))
    }
    NSGraphicsContext.restoreGraphicsState()
    return (rep, reported)
}
/// What is cached now: name, its point size (asked for), its pixel size.
func tileReport() -> (ok: Bool, text: String) {
    let wanted: [(String, CGFloat, CGFloat)] = [("sky", -1, AmbulanceArt.tileHeight), ("skyline", AmbulanceArt.tileWidth, AmbulanceArt.tileHeight),
                                                ("street", AmbulanceArt.streetPeriod, L.height - AmbulanceArt.streetTop)]
    var ok = true, parts: [String] = []
    for (name, w0, h) in wanted {
        guard let t = AmbulanceArt.tiles[name] else { ok = false; parts.append("\(name) missing"); continue }
        let w = w0 < 0 ? t.width : w0
        // at least 2 px per pt both ways, drawn back at exactly its own size (pixels / scale: never stretched)
        ok = ok && t.width == w && CGFloat(t.image.width) >= 2 * w && CGFloat(t.image.height) >= 2 * h && t.scale >= 2
            && abs(t.pointSize.width - w) < 1 / t.scale && abs(t.pointSize.height - h) < 1 / t.scale
        parts.append("\(name) \(Int(w)) x \(Int(h)) pt -> \(t.image.width) x \(t.image.height) px")
    }
    return (ok, parts.joined(separator: ", "))
}
do {
    let e = scenes[3].make(988)
    // the real bar's context can report 1x (v1.41.1's Two Cities cached its layers at 1x and came out pixelated)
    AmbulanceArt.forgetTiles()
    let (_, oneX) = renderAt(e, width: 988, scale: 1)
    let r1 = tileReport()
    check("through a context that reports 1x, every picture is still cached at >= 2 px per pt (pixel width >= 2 x its point width)",
          oneX == 1 && r1.ok, "(the context reports \(oneX)x; \(r1.text))")
    // the view itself, outside any window (no backing scale to go by), drawn into a 1x context
    AmbulanceArt.forgetTiles()
    let v = AmbulanceView()
    v.defaults = defaults; v.log = { _ in }                 // never the app's log or its best score
    v.engine.random = seeded(5); v.paused = false; v.now = { 2000 }; v.handleTap(at: 400)
    v.now = { 2012 }; v.tick()
    let (vr, vg) = newSheet(988, 30)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = vg
    drawTopDown(vg, origin: .zero, scale: 1, height: H) { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    _ = vr
    let r2 = tileReport()
    check("...and so through the view itself, outside any window, in a 1x context", r2.ok, "(\(r2.text))")
    v.paused = true
    // (finer than 2x, a 3x context, is checked at the very end: see there)
    check("the scale: max(2, the window's, the context's), in steps of 0.5",
          AmbulanceArt.tileScale(backing: nil, context: nil) == 2 && AmbulanceArt.tileScale(backing: 1, context: nil) == 2
          && AmbulanceArt.tileScale(backing: 2, context: nil) == 2 && AmbulanceArt.tileScale(backing: 3, context: nil) == 3
          && AmbulanceArt.tileScale(backing: 2.000001, context: nil) == 2 && AmbulanceArt.tileScale(backing: 2.2, context: nil) == 2.5)
    // the pictures are the vectors: at 2x, a frame from the pictures (made through the 1x context) and one drawn all in
    // vectors match, at moments whose scroll falls between pixels
    AmbulanceArt.forgetTiles()
    _ = renderAt(e, width: 988, scale: 1)
    var worst = 0.0, moments = 0
    let sess = Session(seed: 11, width: 988, player: .perfectCollector)
    for t in [3.0, 17.3, 41.77, 66.01] {
        while sess.e.gameTime < t && sess.e.phase == .playing { sess.step(dt: 1.0 / 60) }
        let (cached, _) = renderAt(sess.e, width: 988, scale: 2)
        AmbulanceArt.drawsFromCache = false
        let (vector, _) = renderAt(sess.e, width: 988, scale: 2)
        AmbulanceArt.drawsFromCache = true
        worst = max(worst, meanDiff(cached, vector)); moments += 1
    }
    check("at 2x, a frame from the pictures matches the same frame drawn in vectors (as sharp as the vectors)",
          worst < 0.3, String(format: "(%d moments, worst mean difference %.4f / 255)", moments, worst))
    // they slide by whole pixels: 90 frames at 60 fps at full speed, each frame's skyline and street are exactly the first
    // one's pixels moved by a whole number of pixels (a picture drawn between pixels would blur and shimmer instead)
    func layer(_ draw: () -> Void) -> NSBitmapImageRep {
        let (rep, g) = newSheet(988 * 2, Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H) { draw() }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    /// The largest channel difference between b and a moved right by `dx` pixels, where both have pixels.
    func shifted(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, by dx: Int) -> Int {
        var worst = 0
        let da = a.bitmapData!, db = b.bitmapData!
        for y in 0..<a.pixelsHigh {
            for x in max(0, dx)..<min(a.pixelsWide, a.pixelsWide + dx) {
                let ia = y * a.bytesPerRow + (x - dx) * 4, ib = y * b.bytesPerRow + x * 4
                for c in 0..<4 { worst = max(worst, abs(Int(da[ia + c]) - Int(db[ib + c]))) }
            }
        }
        return worst
    }
    var slideWorst = 0, frames = 0, steps = Set<Int>()
    for (name, period, factor) in [("skyline", AmbulanceArt.tileWidth, 0.18), ("street", AmbulanceArt.streetPeriod, 1.0)] as [(String, CGFloat, Double)] {
        let t0 = 130.0                                         // full speed: 360 pt/s
        func roll(_ k: Int) -> CGFloat { CGFloat(E.distance(at: t0 + Double(k) / 60) * factor) }
        func draw(_ k: Int) -> NSBitmapImageRep {
            layer { name == "skyline" ? AmbulanceArt.drawSkyline(988, scroll: roll(k), scale: 2) : AmbulanceArt.drawStreet(988, roll: roll(k), scale: 2) }
        }
        let first = draw(0)
        var prevLeft = -AmbulanceArt.snap(roll(0).truncatingRemainder(dividingBy: period), 2)
        for k in 1...90 {
            let left = -AmbulanceArt.snap(roll(k).truncatingRemainder(dividingBy: period), 2)
            // how far the picture moved since the first frame, in pixels (it wraps every period)
            var moved = (left - (-AmbulanceArt.snap(roll(0).truncatingRemainder(dividingBy: period), 2))) * 2
            moved = moved.truncatingRemainder(dividingBy: period * 2); if moved > 0 { moved -= period * 2 }
            var step = Int(((prevLeft - left) * 2).rounded()); if step < 0 { step += Int(period * 2) }   // across a wrap
            steps.insert(step)
            prevLeft = left
            slideWorst = max(slideWorst, shifted(first, draw(k), by: Int(moved.rounded())))
            frames += 1
        }
    }
    check("the skyline and the street slide by whole pixels: every frame at 60 fps is the first one moved, pixel for pixel",
          slideWorst <= 1, "(\(frames) frames at full speed, steps of \(steps.sorted().map(String.init).joined(separator: "/")) px a frame, worst channel difference \(slideWorst) / 255)")
}

var typicalMs = 0.0, layerMs = 0.0
do {
    // a frame's cost at a busy moment of a real game
    let sess = Session(seed: 3, width: 988, player: .perfectCollector)
    _ = sess.play(seconds: 70)
    let e = sess.e
    let (_, ctx) = newSheet(988 * 2, Int(H * 2))
    _ = render(e, width: 988)                        // the skyline tile is made once, before timing
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    let n = 200, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(ctx, origin: .zero, scale: 2, height: H) { AmbulanceArt.draw(e, in: NSRect(x: 0, y: 0, width: 988, height: H)) } }
    NSGraphicsContext.restoreGraphicsState()
    typicalMs = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    print(String(format: "  into a 2x bitmap at 988 pt, 70 s into a game (%d things on the road): %.2f ms a frame -> %.1f%% of a core at 60 fps",
                 e.things.count, typicalMs, typicalMs * 60 / 10))
    check("a frame costs under 2 ms", typicalMs < 2, String(format: "(%.2f ms)", typicalMs))
    // the bar's way: the view in a layer-backed window, drawn by Core Animation
    let v = AmbulanceView()
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    root.wantsLayer = true
    win.contentView = root
    v.frame = root.bounds
    root.addSubview(v)
    win.orderFrontRegardless()
    v.defaults = defaults
    v.log = { _ in }                                         // the bot's start is not for the app's log
    v.engine.random = seeded(3)
    // a careful bot plays the view's own engine a minute in, then every frame is drawn the bar's way
    let bot = Session(seed: 3, width: 988, player: .perfectCollector, engine: v.engine)
    while bot.e.gameTime < 60 { bot.step(dt: 1.0 / 60) }
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<60 {
        bot.step(dt: 1.0 / 60)                       // one frame at 60 fps
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded()
        CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    layerMs = times[times.count / 2]
    print(String(format: "  through a layer-backed window (the bar's way, %.0fx), a minute into a game: median %.2f ms, worst %.2f ms (%d frames drawn) -> %.1f%% of a core at 60 fps",
                 win.backingScaleFactor, times[times.count / 2], times.last!, v.framesDrawn, times[times.count / 2] * 60 / 10))
    check("drawn by Core Animation in a window: median under 3 ms", times[times.count / 2] < 3 && v.framesDrawn > 60)
    let wt = ["sky", "skyline", "street"].compactMap { AmbulanceArt.tiles[$0] }
    check("in the window the pictures are kept at its pixels per point, and never under 2x",
          wt.count == 3 && wt.allSatisfy { $0.scale >= max(2, win.backingScaleFactor) && CGFloat($0.image.width) >= $0.width * $0.scale - 1e-6 },
          "(window \(win.backingScaleFactor)x; " + wt.map { "\(Int($0.width)) pt -> \($0.image.width) px" }.joined(separator: ", ") + ")")
    v.paused = true
    win.orderOut(nil)
}

// ============================================================ 6. stills at real size
func sheet(_ width: CGFloat, mag: CGFloat, name: String) {
    let rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(width * 2 * mag) + 40, Int(rowH * CGFloat(scenes.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in scenes.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.name, 20, y0 + H * 2 * mag + 6, size: 15)
        g.cgContext.draw(render(s.make(width), width: width).cgImage!, in: CGRect(x: 20, y: y0, width: width * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, name)
}
sheet(988, mag: 1, name: outPath)                   // the whole bar at exactly the Touch Bar's pixels
sheet(572, mag: 1, name: path("572"))
// close-ups: the first 330 pt of the bar (the ‹, the HUD, the ambulance and the road just ahead), magnified 3x, and the
// right end (the score, the seats)
for (half, x0, cw) in [("left", 0, 330), ("right", 658, 330)] as [(String, CGFloat, CGFloat)] {
    let mag: CGFloat = 3, rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(cw * 2 * mag) + 40, Int(rowH * CGFloat(scenes.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in scenes.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.name, 20, y0 + H * 2 * mag + 6, size: 15)
        let full = render(s.make(988), width: 988).cgImage!
        let crop = full.cropping(to: CGRect(x: x0 * 2, y: 0, width: cw * 2, height: H * 2))!
        g.cgContext.draw(crop, in: CGRect(x: 20, y: y0, width: cw * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path(half))
}
// the cast, close up: real size (2x) magnified 6x
do {
    let zoom: CGFloat = 6
    let cast: [(String, CGFloat, (E) -> Void)] = [
        ("ambulance", 40, { _ in }),
        ("car", 34, { e in e.debugPlace(.car, lane: 1, x: 205) }),
        ("service taxi", 36, { e in e.debugPlace(.taxi, lane: 1, x: 205, speed: 30, stopAt: 0.02) }),
        ("scooter (warning)", 34, { e in e.debugPlace(.scooter, lane: 1, x: 205, speed: 30, changeAt: 0.3) }),
        ("pothole", 30, { e in e.debugPlace(.pothole, lane: 1, x: 205) }),
        ("ka'ak cart", 30, { e in e.debugPlace(.cart, lane: 1, x: 205) }),
        ("patients", 46, { e in for i in 0..<3 { e.debugPlace(.patient, lane: 1, x: 205 + CGFloat(i) * 14) } }),
    ]
    let H2 = H * 2
    let total = cast.reduce(0) { $0 + $1.1 * 2 * zoom + 16 } + 16
    let (close, cg) = newSheet(Int(total), Int(H2 * zoom) + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    var ox: CGFloat = 16
    for (name, cw, build) in cast {
        let e = staged(988, at: 20) { e, _ in build(e); e.advance(to: 100.05) }
        let full = render(e, width: 988).cgImage!
        let x0: CGFloat = name == "ambulance" ? L.ambulanceX - 6 : 205 - 18
        let crop = full.cropping(to: CGRect(x: x0 * 2, y: 0, width: cw * 2, height: H2))!
        cg.cgContext.draw(crop, in: CGRect(x: ox, y: 10, width: cw * 2 * zoom, height: H2 * zoom))
        label(name, ox, H2 * zoom + 16, size: 16)
        ox += cw * 2 * zoom + 16
    }
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("cast"))
}

// ============================================================ 7. a bot's game as a GIF (the human-like player who reacts)
do {
    // a whole game, short enough to watch: its first 15 s (the start, the first patients) and its last 30 s (full speed,
    // the crashes, the game-over screen)
    var chosen: UInt64 = 1, length = 0.0
    for s in 1...200 {
        let r = Session(seed: UInt64(s), width: 988, player: .human).play(seconds: 200)
        if r.saved >= 3 && r.crashes == 3 && r.seconds < 150 { chosen = UInt64(s); length = r.seconds; break }
    }
    let fps = 12.0
    var frames: [CGImage] = []
    var nextFrame = 0.0
    let sess = Session(seed: chosen, width: 988, player: .human)
    let res = sess.play(seconds: 200) { e in
        let gt = e.gameTime
        if gt >= nextFrame && (gt < 15 || gt > length - 30) { frames.append(render(e, width: 988).cgImage!); nextFrame = gt + 1 / fps }
    }
    let e = sess.e
    var t = e.now
    if e.phase == .over { for _ in 0..<Int(3.5 * fps) { t += 1 / fps; e.advance(to: t); frames.append(render(e, width: 988).cgImage!) } }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("game", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print(String(format: "\nGIF: road #%d, a %.0f s game (its first 15 s and last 30 s), score %d, %d picked up, %d saved, %d crash(es); %d frames at %.0f fps",
                 chosen, res.seconds, res.score, res.picked, res.saved, res.crashes, frames.count, fps))
}

// ============================================================ 8. finer than 2x, LAST
// Drawn once at 3x, CoreGraphics keeps the shared gradients' shading finer from then on, and every later 2x frame's
// gradients dither a level or two differently: this goes last so the stills above stay comparable with earlier builds.
do {
    // a 3x context: the pictures follow the context, never stretched up from 2x
    AmbulanceArt.forgetTiles()
    let (_, threeX) = renderAt(E(width: 988), width: 988, scale: 3)
    let r3 = ["sky", "skyline", "street"].compactMap { AmbulanceArt.tiles[$0] }
    check("in a 3x context the pictures are made at 3 px per pt", threeX == 3 && r3.count == 3 && r3.allSatisfy { $0.scale == 3 },
          "(" + r3.map { "\(Int($0.width)) pt -> \($0.image.width) px" }.joined(separator: ", ") + ")")
}

defaults.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
      + "\nwrote \(outPath), -572.png, -left.png, -right.png, -cast.png and -game.gif")
if failures > 0 { exit(1) }
