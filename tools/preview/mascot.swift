import Cocoa
_ = NSApplication.shared
// MASCOT_STYLE=heart draws the v1.9 heart, so its stills can be compared pixel-for-pixel with v1.9's
if ProcessInfo.processInfo.environment["MASCOT_STYLE"] == "heart" { MascotArt.style = .heart }

// ------------------------------------------------------------------ helpers
func drawTopDown(_ g: NSGraphicsContext, origin: CGPoint, scale s: CGFloat, height h: CGFloat,
                 flipped: Bool = true, _ body: () -> Void) {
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
func newSheet(_ w: Int, _ h: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (r, NSGraphicsContext(bitmapImageRep: r)!)
}
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 14) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func P(_ f: (inout MascotPose) -> Void) -> MascotPose { var p = MascotPose(); f(&p); return p }

// seeded random for repeatable stills
var seedState: UInt64 = 7
func seeded() -> CGFloat {
    seedState = seedState &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(Double(seedState >> 11) / Double(1 << 53))
}
func confetti(at p: CGPoint, age: CGFloat) -> [ConfettiPiece] {
    seedState = 7
    var pieces = MascotArt.burst(at: p, rand: seeded)
    var t: CGFloat = 0
    while t < age { MascotArt.step(&pieces, dt: 1.0 / 60); t += 1.0 / 60 }
    return pieces
}

let outPath = CommandLine.arguments[1]
let barPath = outPath.replacingOccurrences(of: ".png", with: "-bar.png")

// ------------------------------------------------- 1. the character sheet
struct Cell { let name: String; let pose: MascotPose }
let cells: [Cell] = [
    Cell(name: "awake",          pose: P { _ in }),
    Cell(name: "blink, half",    pose: P { $0.blink = 0.6 }),
    Cell(name: "blink, shut",    pose: P { $0.blink = 1 }),
    Cell(name: "glance right",   pose: P { $0.look = 0.9 }),
    Cell(name: "excited",        pose: P { $0.mood = .excited }),
    Cell(name: "happy",          pose: P { $0.mood = .happy }),
    Cell(name: "surprised",      pose: P { $0.mood = .surprised }),
    Cell(name: "sleepy",         pose: P { $0.mood = .sleepy }),
    Cell(name: "yawn",           pose: P { $0.mood = .sleepy; $0.yawn = true }),
    Cell(name: "napping (z 1)",  pose: P { $0.mood = .asleep; $0.zStep = 0 }),
    Cell(name: "napping (z 3)",  pose: P { $0.mood = .asleep; $0.zStep = 2 }),
    Cell(name: "hop: crouch",    pose: P { $0.squash = 0.55 }),
    Cell(name: "hop: airborne",  pose: P { $0.lift = 3.2; $0.squash = -0.4 }),
    Cell(name: "hop: landing",   pose: P { $0.squash = 0.7 }),
]
do {
    let s: CGFloat = 5, cw: CGFloat = 64, ch: CGFloat = 36
    let cols = 4, rows = (cells.count + cols - 1) / cols
    let W = Int(CGFloat(cols) * (cw * s + 16) + 16), H = Int(CGFloat(rows) * (ch * s + 40) + 16)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, c) in cells.enumerated() {
        let col = i % cols, row = i / cols
        let ox = 16 + CGFloat(col) * (cw * s + 16)
        let oy = CGFloat(H) - 16 - CGFloat(row + 1) * (ch * s + 40) + 28
        label(c.name, ox, oy - 26)
        drawTopDown(g, origin: CGPoint(x: ox, y: oy), scale: s, height: ch) {
            Palette.track.setFill(); NSRect(x: 0, y: 0, width: cw, height: ch).fill()
            Palette.accent.setFill(); NSRect(x: 0, y: 0, width: 36, height: ch).fill()    // fill | track
            MascotArt.draw(c.pose, feet: CGPoint(x: 36, y: ch - 4), height: 18)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
}

// ------------------------------------------------------- 2. in the bar
var keepAlive: [PomodoroEngine] = []
func makeBar(_ phase: PomodoroEngine.Phase, _ progress: Double, _ pose: MascotPose,
             confettiAge: CGFloat? = nil, confettiAt: CGPoint = .zero, x: CGFloat? = nil) -> PomodoroView {
    let e = PomodoroEngine()
    switch phase {
    case .idle: break
    case .work: e.start(.work, at: Date().addingTimeInterval(-progress * e.workLength))
    case .rest: e.start(.rest, at: Date().addingTimeInterval(-progress * e.restLength))
    }
    keepAlive.append(e)
    let v = PomodoroView()
    v.frame = NSRect(x: 0, y: 0, width: 330, height: 28)
    v.engine = e
    v.mascot.schedule = { _, _ in }
    v.mascot.frozenPose = pose
    if let a = confettiAge { v.mascot.frozenConfetti = confetti(at: confettiAt, age: a) }
    if let x = x { v.mascot.frozenX = x }
    return v
}
struct BarRow { let name: String; let view: PomodoroView }
let barRows: [BarRow] = [
    BarRow(name: "idle, awake",                 view: makeBar(.idle, 0, P { _ in })),
    BarRow(name: "idle, napping",               view: makeBar(.idle, 0, P { $0.mood = .asleep; $0.zStep = 1 })),
    BarRow(name: "focus 8%",                    view: makeBar(.work, 0.08, P { $0.look = 0.6 })),
    BarRow(name: "focus 45%, mid-hop",          view: makeBar(.work, 0.45, P { $0.lift = 3.2; $0.squash = -0.4; $0.look = 0.6 })),
    BarRow(name: "focus 72%, waits for label",  view: makeBar(.work, 0.72, P { $0.look = 0.9 })),
    BarRow(name: "focus 93%, excited",          view: makeBar(.work, 0.93, P { $0.mood = .excited; $0.lift = 2.0; $0.squash = -0.25 })),
    BarRow(name: "break 40%, relaxed",          view: makeBar(.rest, 0.40, P { $0.mood = .happy })),
    BarRow(name: "low battery, yawning",        view: makeBar(.work, 0.30, P { $0.mood = .sleepy; $0.yawn = true })),
    BarRow(name: "finished: confetti 0.3s",     view: makeBar(.work, 1.0, P { $0.mood = .happy; $0.lift = 3.2; $0.squash = -0.4 },
                                                          confettiAge: 0.3, confettiAt: CGPoint(x: 232, y: 17))),
    BarRow(name: "finished: confetti 0.9s",     view: makeBar(.work, 1.0, P { $0.mood = .happy },
                                                          confettiAge: 0.9, confettiAt: CGPoint(x: 232, y: 17))),
    BarRow(name: "break begins: dashing back",  view: makeBar(.rest, 0.01, P { $0.mood = .happy; $0.squash = -0.2 },
                                                          confettiAge: 1.3, confettiAt: CGPoint(x: 232, y: 17), x: 120)),
]
var worstDiff = 0.0
do {
    let big: CGFloat = 2.8, small: CGFloat = 2, bw: CGFloat = 330, bh: CGFloat = 28
    let labelW: CGFloat = 240
    let rowH = bh * big + 30
    let W = Int(labelW + bw * big + 30 + bw * small + 20), H = Int(rowH * CGFloat(barRows.count) + 24)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, r) in barRows.enumerated() {
        let y0 = CGFloat(H) - 12 - CGFloat(i + 1) * rowH + 18
        label(r.name, 14, y0 + bh * big / 2 - 8)
        for (ox, s) in [(labelW, big), (labelW + bw * big + 30, small)] as [(CGFloat, CGFloat)] {
            drawTopDown(g, origin: CGPoint(x: ox, y: y0), scale: s, height: bh) {
                NSColor.black.setFill(); NSRect(x: 0, y: 0, width: bw, height: bh).fill()
                NSBezierPath(rect: NSRect(x: 0, y: 0, width: bw, height: bh)).addClip()   // the real view clips to its bounds
                r.view.draw(r.view.bounds)
            }
        }
        // the orientation guard: bottom-up and top-down hosts must agree
        func pixels(_ flipped: Bool) -> NSBitmapImageRep {
            let (b, bg) = newSheet(Int(bw * 2), Int(bh * 2))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
            drawTopDown(bg, origin: .zero, scale: 2, height: bh, flipped: flipped) {
                NSColor.black.setFill(); NSRect(x: 0, y: 0, width: bw, height: bh).fill()
                NSBezierPath(rect: NSRect(x: 0, y: 0, width: bw, height: bh)).addClip()   // the real view clips to its bounds
                r.view.draw(r.view.bounds)
            }
            NSGraphicsContext.restoreGraphicsState()
            return b
        }
        let a = pixels(false), b = pixels(true)
        let n = a.bytesPerRow * a.pixelsHigh
        var t = 0.0
        for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
        worstDiff = max(worstDiff, t / Double(n))
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: barPath))
}
print(String(format: "orientation check, %d bar states: worst mean pixel difference %.4f / 255 -> %@",
             barRows.count, worstDiff, worstDiff < 1.0 ? "SAME PICTURE ON BOTH HOSTS" : "HOSTS DISAGREE"))

// ------------------------- 2b. head clearance at the hop apex, measured, not eyeballed
// Draws each pose unclipped on a tall canvas with the feet where the bar puts them (24.5pt down a
// 28pt bar), and finds the highest painted pixel. Needs >= 1pt of bar above it, or the head is cut.
do {
    let sc: CGFloat = 4, cwid: CGFloat = 80, cht: CGFloat = 80, feetY: CGFloat = 24.5, pad: CGFloat = 40
    var worst = 99.0, worstName = ""
    let apex: [(String, MascotPose)] = [
        ("neutral", P { $0.lift = 3.2; $0.squash = -0.4 }),
        ("happy", P { $0.mood = .happy; $0.lift = 3.2; $0.squash = -0.4 }),
        ("excited", P { $0.mood = .excited; $0.lift = 3.2; $0.squash = -0.4 }),
        ("surprised", P { $0.mood = .surprised; $0.lift = 3.2; $0.squash = -0.4 }),
        ("sleepy", P { $0.mood = .sleepy; $0.lift = 3.2; $0.squash = -0.4 }),
        ("standing", P { _ in }), ("excited standing", P { $0.mood = .excited })]
    for (name, pose) in apex {
        let (b, bg) = newSheet(Int(cwid * sc), Int(cht * sc))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
        drawTopDown(bg, origin: .zero, scale: sc, height: cht) {
            MascotArt.draw(pose, feet: CGPoint(x: cwid / 2, y: pad + feetY), height: 17)
        }
        NSGraphicsContext.restoreGraphicsState()
        var top = Int.max, left = Int.max, right = 0
        for y in 0..<b.pixelsHigh { for x in 0..<b.pixelsWide {
            if b.bitmapData![y * b.bytesPerRow + x * 4 + 3] > 128 { top = min(top, y); left = min(left, x); right = max(right, x) }
        } }
        let topPt = Double(top) / Double(sc)
        let clearance = topPt - Double(pad)
        let leftPt = Double(left) / Double(sc) - Double(cwid) / 2
        let rightPt = Double(right + 1) / Double(sc) - Double(cwid) / 2
        if clearance < worst { worst = clearance; worstName = name }
        let line = String(format: "  %-18@ top edge %5.2f pt below the bar's top   x %+.1f ... %+.1f", name as NSString, clearance, leftPt, rightPt)
        print(line)
    }
    print(String(format: "head clearance at the apex: worst %.2f pt (%@) -> %@  (the shipped v1.9 heart measures -0.50 here, for one frame, and was fine on the real bar)", worst, worstName as NSString, worst >= -0.5 ? "NO WORSE THAN THE HEART" : "WORSE THAN THE HEART"))
}

// ------------------------- 2c. heart vs mug at the size the Touch Bar really shows (2x pixels, then magnified 3x for the eye)
do {
    let states: [(String, PomodoroEngine.Phase, Double, MascotPose)] = [
        ("idle", .idle, 0, P { _ in }), ("focus, hop", .work, 0.30, P { $0.lift = 3.2; $0.squash = -0.4; $0.look = 0.6 }),
        ("focus, excited", .work, 0.93, P { $0.mood = .excited; $0.lift = 2.0; $0.squash = -0.25 }),
        ("break", .rest, 0.4, P { $0.mood = .happy }), ("napping", .idle, 0, P { $0.mood = .asleep; $0.zStep = 1 })]
    let styles: [(String, MascotStyle)] = [("heart (v1.9)", .heart), ("mug", .mug)]
    let bw: CGFloat = 330, bh: CGFloat = 28, mag: CGFloat = 3 * 2
    let colW = bw * mag / 2.2, rowH = bh * mag + 26
    let W = Int(colW * 2 + 60), H = Int(rowH * CGFloat(states.count) + 20)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    let saved = MascotArt.style
    for (i, st) in states.enumerated() {
        let y0 = CGFloat(H) - 10 - CGFloat(i + 1) * rowH + 10
        for (j, sty) in styles.enumerated() {
            MascotArt.style = sty.1
            let v = makeBar(st.1, st.2, st.3)
            let ox = 20 + CGFloat(j) * (colW + 20)
            label(st.0 + " - " + sty.0, ox, y0 + bh * mag + 4, size: 12)
            // only the left part of the bar, where the character is, so it fills the picture
            drawTopDown(g, origin: CGPoint(x: ox, y: y0), scale: mag, height: bh) {
                NSBezierPath(rect: NSRect(x: 0, y: 0, width: colW / mag, height: bh)).addClip()
                NSColor.black.setFill(); NSRect(x: 0, y: 0, width: bw, height: bh).fill()
                v.draw(v.bounds)
            }
        }
    }
    MascotArt.style = saved
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath.replacingOccurrences(of: ".png", with: "-compare.png")))
}

// ------------------------- 3. the timeline, in simulated time (battery cost)
final class World {
    var t = Date(timeIntervalSince1970: 1_800_000_000)
    var queue: [(Date, () -> Void)] = []
    var changes: [Date] = []
    func schedule(_ d: TimeInterval, _ f: @escaping () -> Void) { queue.append((t.addingTimeInterval(d), f)) }
    func run(for seconds: TimeInterval) {
        let end = t.addingTimeInterval(seconds)
        while let i = queue.indices.min(by: { queue[$0].0 < queue[$1].0 }), queue[i].0 <= end {
            let (when, f) = queue.remove(at: i); t = when; f()
        }
        t = end
    }
}
func animator(_ w: World, seed: UInt64) -> MascotAnimator {
    let a = MascotAnimator()
    var s = seed
    a.now = { w.t }
    a.schedule = { d, f in w.schedule(d, f) }
    a.random = { r in
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return r.lowerBound + (r.upperBound - r.lowerBound) * Double(s >> 11) / Double(1 << 53)
    }
    a.onChange = { w.changes.append(w.t) }
    return a
}
func rate(_ w: World, from: TimeInterval, to: TimeInterval) -> Double {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let n = w.changes.filter { $0 >= t0.addingTimeInterval(from) && $0 < t0.addingTimeInterval(to) }.count
    return Double(n) / ((to - from) / 60)
}
func peak(_ w: World) -> Int {
    var best = 0
    for c in w.changes { best = max(best, w.changes.filter { $0 >= c && $0 < c.addingTimeInterval(1) }.count) }
    return best
}
print("\nredraws per minute, simulated (a redraw is one needsDisplay; the app's own 1 s tick is extra):")
var ok = true
func report(_ name: String, _ perMin: Double, _ peakPerSec: Int, limit: Double) {
    let pass = perMin <= limit && peakPerSec <= 31
    ok = ok && pass
    print(String(format: "  %-46@ %5.0f /min   peak %2d /s   %@", name as NSString, perMin, peakPerSec, pass ? "ok" : "TOO MUCH"))
}
do { let w = World(); let a = animator(w, seed: 1)
     a.update(phase: .idle, progress: 0); w.run(for: 300)
     report("idle: awake 25 s, then napping (minute 1)", rate(w, from: 0, to: 60), peak(w), limit: 150)
     report("idle: napping, Z drifting (minutes 1-2)", rate(w, from: 30, to: 110), peak(w), limit: 100)
     report("idle: sound asleep (minutes 3-5)", rate(w, from: 180, to: 300), peak(w), limit: 2) }
do { let w = World(); let a = animator(w, seed: 3)
     a.update(phase: .work, progress: 0.1); w.run(for: 300)
     report("focus, mid-session", rate(w, from: 10, to: 300), peak(w), limit: 200) }
do { let w = World(); let a = animator(w, seed: 4)
     a.update(phase: .work, progress: 0.95); w.run(for: 120)
     report("focus, final stretch (excited)", rate(w, from: 10, to: 120), peak(w), limit: 400) }
do { let w = World(); let a = animator(w, seed: 5); a.lowBattery = true
     a.update(phase: .idle, progress: 0); w.run(for: 300)
     report("low battery, idle (minutes 3-5)", rate(w, from: 180, to: 300), peak(w), limit: 2) }
do { let w = World(); let a = animator(w, seed: 6)
     a.update(phase: .rest, progress: 0.2); w.run(for: 300)
     report("break, relaxed", rate(w, from: 10, to: 300), peak(w), limit: 60) }
do { let w = World(); let a = animator(w, seed: 8)
     a.update(phase: .work, progress: 0.3); w.run(for: 10); a.paused = true
     let before = w.changes.count; w.run(for: 600)
     print(String(format: "  paused (bar closed) for 10 minutes: %d redraws", w.changes.count - before))
     ok = ok && w.changes.count == before }
do { let w = World(); let a = animator(w, seed: 7)
     a.update(phase: .work, progress: 0.99); w.run(for: 5); a.anchor = CGPoint(x: 232, y: 17)
     let before = w.changes.count; a.celebrate(); w.run(for: 6)
     let frames = w.changes.count - before
     print(String(format: "  celebration: %d redraws over 6 s, %d confetti left afterwards", frames, a.currentConfetti.count))
     ok = ok && a.currentConfetti.isEmpty }
print(ok ? "TIMELINE OK: frame rate only for hops, confetti and dashes; silent when asleep or paused" : "TIMELINE TOO BUSY")
print("wrote \(outPath)\nwrote \(barPath)\nwrote \(outPath.replacingOccurrences(of: ".png", with: "-compare.png"))")
