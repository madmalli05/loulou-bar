import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// Mug Run, proved offscreen: collisions, the timing slack the player really gets, whether the game is FAIR
// (a perfect player must never be killed by the generator), how hard it is for a human-like player,
// what a frame costs, stills of every state, and an animated GIF of a run.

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
func render(_ e: MugRunEngine, scale s: CGFloat) -> NSBitmapImageRep {
    let W = e.width, H = MugRunEngine.height
    let (rep, g) = newSheet(Int(W * s), Int(H * s))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    drawTopDown(g, origin: .zero, scale: s, height: H) { MugRunArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H)) }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let W = MugRunView.preferredWidth
let outPath = CommandLine.arguments[1]
let T = MugRunEngine.airTime
let mugX = MugRunEngine.mugX

func makeEngine(seed: UInt64) -> MugRunEngine {
    let e = MugRunEngine(width: W)
    var s = seed &* 2862933555777941757 &+ 3037000493
    e.random = { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
    return e
}
struct Rng { var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(1e-9, next()), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) } }

// ============================================================ 1. collisions
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
print("collisions and rules:")
func runUntilPassed(_ e: MugRunEngine, dt: Double = 1.0 / 240, limit: Double = 3) {
    var t = 0.0
    while e.phase == .running && t < limit && (e.obstacles.contains { $0.x + $0.w > mugX - 12 } || t < 0.01) { e.step(dt); t += dt }
}
for kind in [MugRunEngine.Kind.pill, .doublePill, .syringe, .spike] {
    let e = makeEngine(seed: 1); e.debugSetRunTime(0); e.inject(MugRunEngine.make(kind, x: mugX + 70))
    runUntilPassed(e)
    check("standing still, a \(kind) kills", e.phase == .dead)
}
let fly = makeEngine(seed: 1); fly.debugSetRunTime(0); fly.inject(MugRunEngine.make(.fly, x: mugX + 70)); runUntilPassed(fly)
check("standing still, a mosquito overhead is harmless", fly.phase == .running)
let flyHop = makeEngine(seed: 1); flyHop.debugSetRunTime(0); flyHop.inject(MugRunEngine.make(.fly, x: mugX + 120 * Float(0.2).cgf)); flyHop.tap()
runUntilPassed(flyHop)
check("hopping into a mosquito kills", flyHop.phase == .dead)
extension Float { var cgf: CGFloat { CGFloat(self) } }

// ============================================================ 2. the timing slack the player really gets
print("\nhow forgiving is the timing? (the band of launch times that still clear it, +- milliseconds around the ideal)")
func slackMs(_ kind: MugRunEngine.Kind, runTime: Double) -> (Double, Double) {
    // the mug runs on the ground for `lead` seconds first (so a launch that is too late really does collide),
    // then hops; d > 0 means the hop came late, d < 0 early, relative to "obstacle centre half a hop ahead"
    var ok: [Double] = []
    let lead = 0.6
    var d = -0.30
    while d <= 0.30 {
        let e = makeEngine(seed: 3); e.debugSetRunTime(runTime)
        let v = e.speed
        let ahead = v * CGFloat(T / 2 - d)
        var o = MugRunEngine.make(kind, x: 0); o.x = mugX + ahead + v * CGFloat(lead) - o.w / 2
        e.inject(o)
        var t = 0.0
        while t < lead && e.phase == .running { e.step(1.0 / 240); t += 1.0 / 240 }
        if e.phase == .running { e.tap() }
        runUntilPassed(e)
        if e.phase == .running { ok.append(d) }
        d += 0.0025
    }
    guard let lo = ok.first, let hi = ok.last else { return (0, 0) }
    return ((hi - lo) / 2 * 1000, (hi + lo) / 2 * 1000)
}
var worstSlack = 999.0
for (label, t) in [("start (150 pt/s)", 0.0), ("middle (240 pt/s)", 18.0), ("top speed (330 pt/s)", 40.0)] {
    var parts: [String] = []
    for k in [MugRunEngine.Kind.pill, .doublePill, .syringe, .spike] {
        let (half, centre) = slackMs(k, runTime: t)
        worstSlack = min(worstSlack, half)
        parts.append(String(format: "%@ +-%.0f (centre %+.0f)", "\(k)", half, centre))
    }
    print("  \(label): " + parts.joined(separator: "   "))
}
check("every obstacle can be cleared with at least +-60 ms of timing error", worstSlack >= 60, String(format: "(worst +-%.0f ms)", worstSlack))

// ============================================================ 3. bots
struct RunResult { var seconds: Double; var score: Int; var killer: MugRunEngine.Kind?; var conflict: Bool; var nearMisses: Int }

/// A player. `noise` = timing error in seconds (std dev); `forget` = chance of missing an obstacle altogether.
func play(seed: UInt64, maxSeconds: Double, noise: Double, forget: Double, dt: Double = 1.0 / 120,
          stopAfter: Double? = nil, onStep: ((MugRunEngine) -> Void)? = nil) -> RunResult {
    let e = makeEngine(seed: seed)
    var rng = Rng(s: seed &* 7919 &+ 17)
    var plan: [CGFloat: Double] = [:]                              // per obstacle: how early/late this player will be
    var skip: Set<CGFloat> = []
    e.tap()
    var conflict = false
    var killer: MugRunEngine.Kind?
    while e.phase == .running && e.time < maxSeconds {
        if e.onGround, !(stopAfter.map { e.time > $0 } ?? false) {
            let ground = e.obstacles.filter { $0.kind != .fly && $0.x + $0.w > mugX - MugRunEngine.mugHalfW }.min { $0.x < $1.x }
            if let o = ground {
                if plan[o.seed] == nil { plan[o.seed] = rng.gauss() * noise; if rng.next() < forget { skip.insert(o.seed) } }
                let d = plan[o.seed]!
                let ahead = o.x + o.w / 2 - mugX
                if ahead <= e.speed * CGFloat(T / 2 - d) && !skip.contains(o.seed) {
                    // would the hop run into a mosquito? then there is no good move: an unfair pattern
                    let flyers = e.obstacles.filter { $0.kind == .fly }
                    let bad = flyers.contains { f in
                        let c = f.x + f.w / 2 - mugX
                        return (c + 8) / e.speed > 0.02 && (c - 8) / e.speed < CGFloat(T) - 0.02
                    }
                    if bad { conflict = true }
                    e.tap()
                }
            }
        }
        onStep?(e)
        e.step(dt)
    }
    if e.phase == .dead {
        let mx0 = mugX - MugRunEngine.mugHalfW
        killer = e.obstacles.filter { $0.x < mugX + 20 && $0.x + $0.w > mx0 - 5 }.first?.kind
    }
    return RunResult(seconds: e.time, score: e.score, killer: killer, conflict: conflict, nearMisses: e.nearMisses)
}

print("\nfairness: a PERFECT player (instant, exact) over 40 different generated levels of 240 s each")
var deaths = 0, conflicts = 0, perfectNear = 0
var firstProblem = ""
for seed in 1...40 {
    let r = play(seed: UInt64(seed), maxSeconds: 240, noise: 0, forget: 0)
    perfectNear += r.nearMisses
    if r.seconds < 239 { deaths += 1; if firstProblem.isEmpty { firstProblem = "seed \(seed) died at \(String(format: "%.1f", r.seconds)) s to a \(r.killer.map { "\($0)" } ?? "?")" } }
    if r.conflict { conflicts += 1 }
}
check("the generator never makes an impossible level", deaths == 0 && conflicts == 0,
      "(\(deaths) of 40 died, \(conflicts) needed a hop under a mosquito\(firstProblem.isEmpty ? "" : "; first: " + firstProblem))")

print("\ndifficulty: a human-like player (timing error +-55 ms, forgets 2% of obstacles) over 400 runs")
var lengths: [Double] = [], scores: [Int] = []
for seed in 1...400 {
    let r = play(seed: UInt64(1000 + seed), maxSeconds: 200, noise: 0.055, forget: 0.02, dt: 1.0 / 60)
    lengths.append(r.seconds); scores.append(r.score)
}
lengths.sort(); scores.sort()
func alive(_ s: Double) -> Double { Double(lengths.filter { $0 >= s }.count) / Double(lengths.count) * 100 }
print(String(format: "  still running after 15 s: %.0f%%   30 s: %.0f%%   60 s: %.0f%%   120 s: %.0f%%", alive(15), alive(30), alive(60), alive(120)))
print(String(format: "  median run %.0f s, median score %d; best 10%% reach %d; worst 10%% die by %.0f s (score %d)",
             lengths[200], scores[200], scores[360], lengths[40], scores[40]))
check("the first 15 seconds are not a wall (at least 70% get through)", alive(15) >= 70, String(format: "(%.0f%%)", alive(15)))
check("it gets hard eventually (fewer than 20% last two minutes)", alive(120) < 20, String(format: "(%.0f%%)", alive(120)))

// ============================================================ 4. a frame's cost
do {
    let e = makeEngine(seed: 9)
    _ = play(seed: 9, maxSeconds: 25, noise: 0, forget: 0, onStep: { _ in })
    let busy = makeEngine(seed: 9); busy.tap()
    var n = 0
    while n < 1500 && busy.phase == .running { busy.step(1.0 / 60); n += 1 }
    let (rep, g) = newSheet(Int(W * 2), Int(MugRunEngine.height * 2))
    let t0 = CFAbsoluteTimeGetCurrent()
    let frames = 600
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    for _ in 0..<frames {
        drawTopDown(g, origin: .zero, scale: 2, height: MugRunEngine.height) { MugRunArt.draw(busy, in: NSRect(x: 0, y: 0, width: W, height: MugRunEngine.height)) }
    }
    NSGraphicsContext.restoreGraphicsState()
    _ = rep; _ = e
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(frames) * 1000
    print(String(format: "\nframe cost: %.2f ms to draw at 2x -> about %.1f%% of one core at 60 fps, and only while a run is on", ms, ms * 60 / 10))
}

// ============================================================ 5. both hosts agree
do {
    let v = MugRunView()
    let e = v.engine
    e.random = makeEngine(seed: 4).random
    e.tap()
    for _ in 0..<420 { if e.onGround, let o = e.obstacles.first(where: { $0.x + $0.w > mugX }), o.x + o.w / 2 - mugX <= e.speed * CGFloat(T / 2) { e.tap() }; e.step(1.0 / 60) }
    func pixels(_ flipped: Bool) -> NSBitmapImageRep {
        let (b, bg) = newSheet(Int(W * 2), Int(MugRunEngine.height * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: 2, height: MugRunEngine.height, flipped: flipped) {
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: MugRunEngine.height).fill()
            v.draw(v.bounds)
        }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
    let a = pixels(false), b = pixels(true)
    var t = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    let diff = t / Double(n)
    check("the view draws the same picture on a bottom-up and a top-down host", diff < 1, String(format: "(mean pixel difference %.4f / 255)", diff))
}

// ============================================================ 6. stills of every state
struct Shot { let name: String; let rep: NSBitmapImageRep }
var shots: [Shot] = []
do {
    let title = makeEngine(seed: 1); title.step(1.0)
    let titleBest = MugRunEngine(width: W, best: 456); titleBest.step(1.0)
    shots.append(Shot(name: "title screen (a best score is remembered)", rep: render(titleBest, scale: 4)))
    var got: Set<String> = []
    let e = makeEngine(seed: 5)
    var rng = Rng(s: 99)
    e.tap()
    func grab(_ key: String, _ name: String, when: Bool) { if when && !got.contains(key) { got.insert(key); shots.append(Shot(name: name, rep: render(e, scale: 4))) } }
    var died = false
    var stopHops = false
    while e.time < 60 && !(e.phase == .dead && e.deadTime > 1.2) {
        if e.phase == .running {
            if e.onGround && !stopHops {
                if let o = e.obstacles.filter({ $0.kind != .fly && $0.x + $0.w > mugX - 4 }).min(by: { $0.x < $1.x }),
                   o.x + o.w / 2 - mugX <= e.speed * CGFloat(T / 2 - 0.0) { e.tap() }
            }
            if e.time > 41 { stopHops = true }                      // let it die on purpose
            grab("early", "running, early on (slow, calm)", when: e.time >= 3.0)
            grab("hop", "mid-hop over an obstacle", when: e.lift > 13 && e.obstacles.contains { abs($0.x + $0.w / 2 - mugX) < 14 && $0.kind != .fly })
            grab("near", "a close call: the mug looks shocked", when: e.time < e.nearMissUntil)
            grab("milestone", "every 100 points: happy", when: e.time < e.milestoneUntil)
            grab("fly", "a mosquito overhead: don't hop now", when: e.onGround && e.obstacles.contains { $0.kind == .fly && $0.x - mugX < 40 && $0.x > mugX - 10 })
            grab("fast", "fast and excited (speed streaks)", when: e.time >= 36)
        } else if e.phase == .dead {
            died = true
            grab("dead1", "game over: tumbling, stars", when: e.deadTime > 0.28)
            grab("dead2", "game over: the score screen", when: e.deadTime > 1.0)
        }
        e.step(1.0 / 120)
        _ = rng.next()
    }
    _ = died
    let (rep, g) = newSheet(Int(W * 4) + 40, (Int(MugRunEngine.height * 4) + 34) * shots.count + 14)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - 10 - CGFloat(i + 1) * (MugRunEngine.height * 4 + 34) + 6
        label(s.name, 20, y0 + MugRunEngine.height * 4 + 4)
        s.rep.draw(in: NSRect(x: 20, y: y0, width: CGFloat(s.rep.pixelsWide), height: CGFloat(s.rep.pixelsHigh)))
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}

// ============================================================ 7. an animated run
do {
    let e = makeEngine(seed: 5)
    let fps = 30.0
    var frames: [NSBitmapImageRep] = []
    e.tap()
    var stop = false
    var restarted = false
    var t = 0.0
    while t < 30 {
        if e.phase == .running {
            if e.time > 14 { stop = true }
            if e.onGround && !stop,
               let o = e.obstacles.filter({ $0.kind != .fly && $0.x + $0.w > mugX - 4 }).min(by: { $0.x < $1.x }),
               o.x + o.w / 2 - mugX <= e.speed * CGFloat(T / 2) { e.tap() }
        } else if e.phase == .dead && e.deadTime > 2.2 && !restarted { e.tap(); restarted = true; stop = false }
        // two engine steps of 1/60 per 30 fps frame
        e.step(1.0 / 60); e.step(1.0 / 60)
        frames.append(render(e, scale: 3))
        t += 1 / fps
        if restarted && e.time > 3 { break }
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-run.gif")) as CFURL,
                                               UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f.cgImage!, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
}
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath) and -run.gif")
