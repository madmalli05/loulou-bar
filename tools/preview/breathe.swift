import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The breathing coach, proved offscreen: the view built exactly as the app builds it (`BreatheView()`) and wired;
// every rhythm's phases exactly their length, the count, the sinusoidal lungs; haptics at every phase change (each
// once, on time, even with late frames); rounds and "Nice"; pause/resume shifting the rest of the set by exactly the
// pause; the host's pause; NO timer while nothing moves; the frame rate (60 fps) never changing the timing; what a tap
// at x does at 988 and 572 pt; both hosts the same picture; a frame's cost (into a bitmap, and through a layer-backed
// window with the real 60 fps timer); stills of every phase at real size at both widths; and GIFs of two rounds.
//
//   bash tools/preview.sh breathe out.png   -> out.png (stills, 3x), -real.png (real 2x pixels), -lungs.png (close up),
//                                              -478.gif, -box.gif, -calm.gif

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
func f3(_ x: Double) -> String { String(format: "%.3f", x) }

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

// The harness never touches her saved rhythm, and never writes the app's log.
let suite = "ca.loulou.preview.breathe"
let store = UserDefaults(suiteName: suite)!
store.removePersistentDomain(forName: suite)
BreatheView.defaults = store
Wardrobe.current = .none
Wardrobe.headphones = false

/// A BreatheView built exactly as the app builds it, on a virtual clock.
final class Rig {
    var clock: CFTimeInterval = 1000
    let view: BreatheView
    var haptics: [(firm: Bool, at: Double)] = []
    var logs: [String] = []
    var exits = 0
    var touches = 0
    init(width: CGFloat = 988, pattern: BreathPattern = .fourSevenEight) {
        store.set(pattern.rawValue, forKey: BreatheView.patternKey)
        view = BreatheView()
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.log = { [unowned self] in self.logs.append($0) }
        view.onHaptic = { [unowned self] firm in self.haptics.append((firm, self.clock)) }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        Rig.all.append(self)
    }
    /// Frames at `fps` for `seconds` (the view's own timer does exactly this on the bar, at BreatheView.fps).
    func run(_ seconds: Double, fps: Double = BreatheView.fps, jitter: ((Int) -> Double)? = nil) {
        let end = clock + seconds
        var n = 0
        while clock < end - 1e-9 {
            clock = min(end, clock + 1 / fps + (jitter?(n) ?? 0))
            view.tick(); n += 1
        }
    }
    var moment: BreathMoment { view.coach.moment(at: view.coach.clock) }
    static var all: [Rig] = []
}

func image(_ v: BreatheView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width, H = v.bounds.height
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}

// ============================================================ 1. built the way the app builds it
print("wiring (the app builds it with BreatheView() and nothing else):")
do {
    let v = BreatheView()
    check("BreatheView() can take her taps (tapViewWiringProblem)", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    check("...and the games' own check agrees (gameWiringProblem)", gameWiringProblem(v) == nil)
    check("BreatheView() ran its own initializer (988 x 30, not the zero frame of NSButton's init())",
          v.frame.size == NSSize(width: 988, height: 30), "(\(Int(v.frame.width)) x \(Int(v.frame.height)))")
    check("borderless, no title, its action aimed at itself", !v.isBordered && v.title.isEmpty && v.target === v && v.action != nil)
    check("nothing ticks before it is on the bar", !v.isTicking && !v.begun)
    // a click through the button's OWN action (performClick sends it, like a tap on the bar; no position here)
    let r = Rig()
    r.view.performClick(nil)
    check("a click through the button's own action reaches the coach (it starts)", r.touches == 1 && r.view.begun && r.view.coach.state == .breathing,
          "(touches \(r.touches), state \(r.view.coach.state))")
    check("...and a tap without a position is logged once (never the ‹ by accident)", r.logs.contains { $0.hasPrefix("breathe: a tap without a position") } && r.exits == 0)
    r.view.performClick(nil)
    check("a second click pauses (no position: the bar, never the ‹)", r.view.coach.state == .paused && r.exits == 0)
    let logsWithout = r.logs.filter { $0.hasPrefix("breathe: a tap without") }.count
    check("the missing position is logged only once", logsWithout == 1, "(\(logsWithout))")
}

// ============================================================ 2. the rhythms, exactly
print("\nthe rhythms (pure timeline, 1 ms steps):")
for p in BreathPattern.allCases {
    let c = BreathCoach(pattern: p)
    _ = c.begin(at: 0)
    var phases: [(BreathStep, Int, Double)] = []
    var rounds: [(Int, Double)] = []
    var dones: [Double] = []
    var t = 0.0
    var maxJump: CGFloat = 0
    var last = c.moment(at: 0).volume
    var counts: [(Int, Double)] = []
    while t < c.setLength + 1 {
        t += 0.001
        for e in c.advance(to: t) {
            switch e {
            case .phase(let s, let r): phases.append((s, r, t))
            case .round(let r): rounds.append((r, t))
            case .done: dones.append(t)
            default: break
            }
        }
        let m = c.moment(at: t)
        maxJump = max(maxJump, abs(m.volume - last)); last = m.volume
        if m.step != nil, counts.last?.0 != m.count { counts.append((m.count, t)) }
    }
    let n = p.phases.count
    let want = (0..<(BreathCoach.rounds * n)).map { (p.phases[$0 % n].step, $0 / n + 1) }
    check("\(p.logName): \(BreathCoach.rounds) rounds of \(p.phases.map { "\($0.length)" }.joined(separator: "-")), each phase once, in order",
          phases.map { $0.0 } == want.map { $0.0 } && phases.map { $0.1 } == want.map { $0.1 }, "(\(phases.count) phases)")
    // exact by construction: every boundary is a whole sum of the lengths
    let exact = (0..<(BreathCoach.rounds * n)).allSatisfy { k in c.boundary(k + 1) - c.boundary(k) == p.phases[k % n].length }
    check("\(p.logName): every phase lasts exactly its length (boundaries are exact sums)", exact && c.boundary(0) == BreathCoach.leadIn,
          "(set \(c.setLength) s = \(BreathCoach.leadIn) lead-in + \(BreathCoach.rounds) x \(p.cycle))")
    var worst = 0.0
    for (k, ph) in phases.enumerated() { worst = max(worst, ph.2 - c.boundary(k)) }
    check("\(p.logName): each phase begins within 1 ms of its time on a 1 ms clock", worst >= 0 && worst < 0.001 + 1e-9, "(worst \(f3(worst * 1000)) ms)")
    check("\(p.logName): rounds 1...\(BreathCoach.rounds), then done once at \(c.setLength) s",
          rounds.map { $0.0 } == Array(1...BreathCoach.rounds) && dones.count == 1 && abs(dones[0] - c.setLength) < 0.0011
          && c.doneAt.map { abs($0 - c.setLength) < 1e-9 } == true,
          "(done at \(f3(dones.first ?? -1)) s, doneAt \(c.doneAt.map(f3) ?? "nil"))")
    // the count: n, n-1 ... 1 per phase, each tick length/n long (calm's 5.5 s: five ticks of 1.1 s)
    let first = p.phases.map { max(1, Int($0.length)) }
    let seq = counts.prefix(first.reduce(0, +)).map { $0.0 }
    let expect = first.flatMap { Array((1...$0).reversed()) }
    var tickWorst = 0.0
    var k = 0
    for (i, ph) in p.phases.enumerated() {
        let ticks = first[i], step = ph.length / Double(ticks)
        for j in 0..<ticks { tickWorst = max(tickWorst, abs(counts[k].1 - (c.boundary(i) + Double(j) * step))); k += 1 }
    }
    check("\(p.logName): the count ticks \(expect.map(String.init).joined(separator: " ")) in round 1, on time",
          Array(seq) == expect && tickWorst < 0.0011, "(worst \(f3(tickWorst * 1000)) ms)")
    check("\(p.logName): the lungs move smoothly (no jump between 1 ms samples)", maxJump < 0.002, "(largest step \(String(format: "%.5f", maxJump)))")
}
do {
    // the inflation: sinusoidal, full in the hold, empty at the end of the out-breath, still at the turns
    let c = BreathCoach(pattern: .fourSevenEight)
    _ = c.begin(at: 0)
    func at(_ t: Double) -> BreathMoment { _ = c.advance(to: t); return c.moment(at: t) }
    let a0 = at(2.0), aMid = at(4.0), a1 = at(5.999), hold = at(9.5), eMid = at(17.0), e1 = at(20.999)
    check("4-7-8 lungs: empty at the start, half at mid in-breath (sinusoidal), full by its end",
          a0.volume < 0.001 && abs(aMid.volume - 0.5) < 1e-6 && a1.volume > 0.9999, "(\(a0.volume), \(aMid.volume), \(a1.volume))")
    check("...full and still through the hold; half at mid out-breath; empty at its end",
          hold.volume == 1 && hold.flow == 0 && abs(eMid.volume - 0.5) < 1e-6 && e1.volume < 1e-4)
    check("...the air flows fastest mid-breath, not at all at the turns", aMid.flow > 0.999 && a0.flow < 0.001 && a1.flow < 0.002)
    let calm = BreathCoach(pattern: .calm)
    _ = calm.begin(at: 0)
    _ = calm.advance(to: 2 + 5.5)
    check("calm: in 5.5 s, out 5.5 s, the turn at exactly 7.5 s", calm.moment(at: 7.4999).step == .inhale && calm.moment(at: 7.5).step == .exhale)
}

// ============================================================ 3. haptics through the view, at 60 fps
print("\nhaptics and the log (the view at 60 fps):")
check("the frame clock is 60 fps (a 1/60 s timer, only while something moves)", BreatheView.fps == 60, "(\(Int(BreatheView.fps)) fps)")
for p in BreathPattern.allCases {
    let r = Rig(pattern: p)
    let start = r.clock
    r.view.begin()
    r.run(r.view.coach.setLength + 3)
    let c = r.view.coach
    let n = p.phases.count
    let expected = (0..<(BreathCoach.rounds * n + 1)).map { start + c.boundary($0) }
    let times = r.haptics.map { $0.at }
    var late = 0.0
    for (i, t) in times.enumerated() where i < expected.count { late = max(late, t - expected[i]) }
    check("\(p.logName): one light haptic per phase change (\(BreathCoach.rounds * n)) + one at \"Nice\", each within a frame",
          times.count == expected.count && !r.haptics.contains { $0.firm } && late >= -1e-9 && late < 1.0 / 60 + 1e-9,
          "(\(times.count) haptics, worst \(f3(late * 1000)) ms late)")
    check("\(p.logName): the log says start, nice", r.logs == ["breathe: start (\(p.logName))", "breathe: nice, 4 rounds of \(p.logName)"], "\(r.logs)")
}
do {
    // late, uneven frames (a busy Mac): still every phase change exactly once
    let r = Rig(pattern: .box)
    r.view.begin()
    r.run(r.view.coach.setLength + 3, fps: 60, jitter: { n in n % 7 == 3 ? 0.31 : (n % 5 == 0 ? 0.05 : 0) })
    check("box, with late uneven frames: still 17 haptics, the set still done once", r.haptics.count == 17 && r.logs.filter { $0.contains("nice") }.count == 1,
          "(\(r.haptics.count))")
}
do {
    // time-based, not frame-based: the same set at 30, 60 and 120 fps ends at the same moment, every haptic lands at the
    // same breathing time (within one frame of each rate), and a given moment is the very same picture
    var ends: [Double] = [], firsts: [[Double]] = [], pics: [NSBitmapImageRep] = []
    for fps in [30.0, 60, 120] {
        let r = Rig(pattern: .fourSevenEight)
        let start = r.clock
        r.view.begin()
        r.run(2 + 19 + 3.5, fps: fps)            // round 2, late in the in-breath (air in the trachea)
        pics.append(image(r.view))
        r.run(r.view.coach.setLength, fps: fps)
        ends.append((r.view.coach.doneAt ?? -1) - start)
        firsts.append(r.haptics.map { $0.at - start })
        r.view.paused = true
    }
    let spread = (ends.max() ?? 0) - (ends.min() ?? 0)
    var hapticWorst = 0.0
    for k in 0..<firsts[0].count where firsts[1].count == firsts[0].count && firsts[2].count == firsts[0].count {
        hapticWorst = max(hapticWorst, abs(firsts[0][k] - firsts[1][k]), abs(firsts[1][k] - firsts[2][k]))
    }
    let samePic = max(meanDiff(pics[0], pics[1]), meanDiff(pics[1], pics[2]))
    check("the frame rate never changes the timing: at 30, 60 and 120 fps the set ends at the same moment, the haptics match",
          spread < 1e-9 && firsts.allSatisfy { $0.count == firsts[0].count } && hapticWorst < 1.0 / 30 + 1e-9,
          String(format: "(ends %.3f s at every rate; haptics within %.1f ms)", ends[0], hapticWorst * 1000))
    check("...and the same moment is the same picture at every rate (60 fps is smoother, never faster)", samePic == 0,
          String(format: "(mean difference %.4f / 255)", samePic))
}

// ============================================================ 4. pause, resume, done, and no timer while nothing moves
print("\npause, resume and the clock:")
do {
    let r = Rig(pattern: .fourSevenEight)
    check("before it is on the bar: no timer", !r.view.isTicking)
    let start = r.clock
    r.view.begin()
    check("breathing: the 60 fps timer runs", r.view.isTicking)
    r.run(2 + 19 + 4 + 3.5)                  // round 2, the middle of the hold
    let before = r.moment
    let L = BreathLayout(width: 988)
    r.view.tap(atX: L.lungsX)
    check("a tap on the bar pauses (round 2, holding)", r.view.coach.state == .paused && before.round == 2 && before.step == .hold,
          "(round \(before.round), \(String(describing: before.step)))")
    check("paused: NO timer at all", !r.view.isTicking)
    let hBefore = r.haptics.count
    r.clock += 30
    r.view.tick()                            // even a stray tick changes nothing
    let during = r.moment
    check("30 s paused: no haptics, the count and the lungs exactly where they were",
          r.haptics.count == hBefore && during.count == before.count && during.volume == before.volume && during.phaseElapsed == before.phaseElapsed)
    r.view.tap(atX: L.lungsX)
    check("a second tap resumes, and the timer is back", r.view.coach.state == .breathing && r.view.isTicking)
    r.run(r.view.coach.setLength + 5)
    let expectedDone = start + r.view.coach.setLength + 30
    let doneAt = r.view.coach.doneAt ?? -1
    check("the rest of the set moved by exactly the 30 s pause", abs(doneAt - expectedDone) < 1e-6, "(done at +\(f3(doneAt - start)) s)")
    check("the log: start, paused in round 2, resumed, nice", r.logs == ["breathe: start (4-7-8)", "breathe: paused in round 2", "breathe: resumed", "breathe: nice, 4 rounds of 4-7-8"], "\(r.logs)")
    check("\"Nice\" settles, then NO timer (nothing moves)", r.view.coach.state == .done && !r.view.isTicking)
    let doneMoment = r.moment
    check("...all four dots, the lungs at rest", doneMoment.roundsDone == 4 && abs(doneMoment.volume - BreathCoach.restingVolume) < 1e-6)
    // a tap once it is done: four more
    r.view.tap(atX: L.lungsX)
    check("a tap after \"Nice\": four more rounds (\"Once more…\")", r.view.coach.state == .breathing && r.moment.roundsDone == 0
          && BreathArt.guideLine(r.moment).word == BreathArt.againLine && r.view.isTicking)
    r.run(2 + 19 * 1.5)
    // the host takes the bar away (the system's X, a greeting): frozen, no timer, logged once
    r.view.paused = true
    let frozen = r.moment
    check("host paused: NO timer, \"stopped after 5 rounds\" logged", !r.view.isTicking && r.logs.last == "breathe: stopped after 5 rounds", "\(r.logs.last ?? "")")
    r.clock += 120
    r.view.tick()
    check("...two minutes off the bar change nothing", r.moment == frozen)
    r.view.paused = false
    r.clock += 1.0 / 60
    r.view.tick()
    check("back on the bar: it goes on from where it was", r.view.isTicking && abs(r.moment.phaseElapsed - frozen.phaseElapsed - 1.0 / 60) < 1e-6
          || (r.moment.phaseIndex != frozen.phaseIndex))
    // paused by her, then the host pauses and resumes: still paused (only her tap resumes)
    r.view.tap(atX: L.lungsX)
    r.view.paused = true
    r.view.paused = false
    check("her pause survives the host's pause: still paused, no timer", r.view.coach.state == .paused && !r.view.isTicking)
    // the ‹ while paused: leaves at once
    let ex = r.exits
    r.view.tap(atX: 10)
    check("the ‹ leaves at any time (even paused)", r.exits == ex + 1)
}
do {
    // the chip: the next rhythm, from its own lead-in; remembered
    let r = Rig(pattern: .fourSevenEight)
    r.view.begin(); r.run(7)
    let L = BreathLayout(width: 988)
    r.view.tap(atX: L.chip.midX)
    check("the chip: 4-7-8 -> box, a fresh set from its lead-in (\"Box breathing\")", r.view.coach.pattern == .box && r.moment.leadIn
          && BreathArt.guideLine(r.moment).word == "Box breathing" && store.string(forKey: BreatheView.patternKey) == "box")
    r.view.tap(atX: L.chip.midX); r.view.tap(atX: L.chip.midX)
    check("...box -> calm -> 4-7-8, and a new view starts with the one she chose last", r.view.coach.pattern == .fourSevenEight
          && Rig(pattern: .calm).view.coach.pattern == .calm)
    check("the chip logs each new start", r.logs.filter { $0.hasPrefix("breathe: start") }.count == 4, "\(r.logs)")
}

// ============================================================ 5. where a tap lands
print("\ntaps (the first 28 pt is the ‹, the chip at the right end, anywhere else pauses or resumes):")
for w in [988, 572] as [CGFloat] {
    let L = BreathLayout(width: w)
    let backs: [CGFloat] = [0, 6, 14, 27.9]
    let chips: [CGFloat] = [L.chip.minX - 7.9, L.chip.midX, L.chip.maxX, w - 0.5]
    let bars: [CGFloat] = [28, 28.5, L.mugX, L.guide.midX, L.lungsX, L.dots.midX, L.chip.minX - 8.5]
    check("at \(Int(w)) pt: \(backs.count) taps on the ‹, \(chips.count) on the chip, \(bars.count) elsewhere land where they should",
          backs.allSatisfy { L.target(at: $0) == .back } && chips.allSatisfy { L.target(at: $0) == .chip } && bars.allSatisfy { L.target(at: $0) == .bar }
          && L.target(at: nil) == .bar,
          String(format: "(chip from x %.0f, its tap zone from %.0f)", L.chip.minX, L.chip.minX - 8))
    // through the view: each lands as it should
    let r = Rig(width: w)
    r.view.begin(); r.run(3)
    r.view.tap(atX: 5)
    let afterBack = (r.exits, r.view.coach.state, r.view.coach.pattern)
    r.view.tap(atX: L.lungsX)
    let afterBar = r.view.coach.state
    r.view.tap(atX: L.chip.midX)
    check("at \(Int(w)) pt, through the view: ‹ exits, the bar pauses, the chip changes the rhythm",
          afterBack.0 == 1 && afterBar == .paused && r.view.coach.pattern == .box && r.touches == 3,
          "(exits \(afterBack.0), \(afterBar), \(r.view.coach.pattern.logName))")
    // the layout: nothing overlaps, everything on the bar
    let mugLeft = L.mugX - 13, mugRight = L.mugX + 13          // the cushion is the widest part
    check("at \(Int(w)) pt: ‹ | mug | guide | lungs | dots | chip in order, none overlapping, all on the bar",
          BreathLayout.backWidth + 8 < mugLeft && mugRight + 6 < L.guide.minX && L.guide.maxX + 8 < L.lungsX - BreathLayout.lungsHalf && L.lungsX + BreathLayout.lungsHalf + 8 < L.dots.minX
          && L.dots.maxX + 16 < L.chip.minX - 8 && L.chip.maxX <= w - 2,
          String(format: "(mug %.0f-%.0f, guide %.0f-%.0f, lungs %.0f-%.0f, dots %.0f-%.0f, chip %.0f-%.0f)", mugLeft, mugRight, L.guide.minX, L.guide.maxX,
                 L.lungsX - BreathLayout.lungsHalf, L.lungsX + BreathLayout.lungsHalf, L.dots.minX, L.dots.maxX, L.chip.minX, L.chip.maxX))
}
do {
    let room = BreathArt.guideWidth
    let widest = BreathArt.guideLines.map { BreathArt.width($0, BreathArt.wordFont) }.max() ?? 0
    check("every line of the guide fits its room", widest <= room, String(format: "(widest %.1f of %.1f pt)", widest, room))
    let chipRoom = BreathLayout.chipWidth - 21 - 6
    let chipWidest = BreathPattern.allCases.map { BreathArt.width($0.chip, BreathArt.chipFont) }.max() ?? 0
    check("every rhythm's name fits the chip", chipWidest <= chipRoom, String(format: "(widest %.1f of %.1f pt)", chipWidest, chipRoom))
}

// ============================================================ 6. nothing pokes out of the bar's top edge
do {
    // the mug at its tallest (full lungs: lifted and stretched; "Nice" with its sparkles), unclipped
    let sc: CGFloat = 2, pad: CGFloat = 20
    var top = CGFloat.infinity
    for (state, v) in [(BreathCoach.State.breathing, CGFloat(1)), (.done, 0)] {
        for age in stride(from: 0.0, through: 1.0, by: 0.05) {
            var m = BreathCoach(pattern: .fourSevenEight).moment(at: 0)
            m.state = state; m.step = state == .breathing ? .hold : nil; m.volume = v; m.doneAge = age
            let (pose, sparkles) = BreathArt.mugPose(m)
            let (rep, g) = newSheet(Int(80 * sc), Int((30 + pad) * sc))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            drawTopDown(g, origin: .zero, scale: sc, height: 30 + pad) {
                let f = CGPoint(x: 40, y: BreathArt.mugFeet(BreathLayout(width: 988)).y + pad)
                MascotArt.draw(pose, feet: f, height: BreathArt.mugHeight)
                if let s = sparkles { MascotArt.drawSparkles(age: s, feet: f) }
            }
            NSGraphicsContext.restoreGraphicsState()
            let data = rep.bitmapData!
            rowLoop: for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 40 {
                    top = min(top, CGFloat(y) / sc - pad); break rowLoop
                }
            }
        }
    }
    check("the mug (breathing in, steam, \"Nice\" sparkles) stays under the bar's top edge", top >= 0, String(format: "(highest pixel %.1f pt from the top)", top))
}

// ============================================================ 7. both hosts, and the cost of a frame
print("\nhosts and cost:")
func rigAt(_ p: BreathPattern, _ t: Double, width: CGFloat = 988) -> Rig {
    let r = Rig(width: width, pattern: p)
    r.view.begin()
    if t > 0 { r.run(t) }
    return r
}
do {
    var worst = 0.0, apart = 999.0
    for (p, t) in [(BreathPattern.fourSevenEight, 0.5), (.fourSevenEight, 3.4), (.fourSevenEight, 9.0), (.fourSevenEight, 17.0),
                   (.box, 15.0), (.calm, 4.8), (.calm, 47.5)] {
        for w in [988, 572] as [CGFloat] {
            let r = rigAt(p, t, width: w)
            let a = image(r.view, flipped: false), b = image(r.view, flipped: true)
            worst = max(worst, meanDiff(a, b))
            let (fl, fg) = newSheet(b.pixelsWide, b.pixelsHigh)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
            fg.cgContext.translateBy(x: 0, y: CGFloat(b.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
            fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh))
            NSGraphicsContext.restoreGraphicsState()
            apart = min(apart, meanDiff(b, fl))
        }
    }
    check("the same picture on a bottom-up and a top-down host (14 moments, both widths)", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    // the busiest moment: mid in-breath, air in the trachea
    let r = rigAt(.fourSevenEight, 3.9)
    let (_, g) = newSheet(988 * 2, 60)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let n = 200, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: 30) { r.view.draw(r.view.bounds) } }
    NSGraphicsContext.restoreGraphicsState()
    let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    check("a frame into a 2x bitmap fits the 60 fps budget (under 5 ms)", ms < 5,
          String(format: "(%.2f ms at 988 pt -> about %.1f%% of a core at 60 fps, only while breathing)", ms, ms * 60 / 10))
}

// stop every virtual rig's timer before the real run loop turns below
for r in Rig.all { r.view.paused = true }

do {
    // the bar's way: a layer-backed window, Core Animation, and the view's OWN 60 fps timer on the real clock
    let v = BreatheView()
    var hs = 0
    var logs: [String] = []
    v.onHaptic = { _ in hs += 1 }
    v.log = { logs.append($0) }
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    root.wantsLayer = true
    win.contentView = root
    v.frame = root.bounds
    root.addSubview(v)
    win.orderFrontRegardless()
    check("it starts by itself when it lands on the bar (in a window)", v.begun && v.isTicking && logs.first == "breathe: start (4-7-8)", "\(logs)")
    let f0 = v.framesDrawn
    RunLoop.main.run(until: Date().addingTimeInterval(1.0))
    let drawn = v.framesDrawn - f0
    check("its own timer draws ~60 frames a second through Core Animation", drawn >= 45 && drawn <= 64, "(\(drawn) frames in 1 s)")
    RunLoop.main.run(until: Date().addingTimeInterval(1.4))
    check("...and the first in-breath came with a haptic (after the 2 s lead-in)", hs == 1 && v.coach.moment(at: v.coach.clock).step == .inhale, "(\(hs))")
    var times: [Double] = []
    for _ in 0..<40 {
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded()
        CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    let med = times[times.count / 2]
    check("a frame through a layer-backed window fits the 60 fps budget (under 5 ms)", med < 5,
          String(format: "(median %.2f ms, worst %.2f ms, 988 pt -> about %.1f%% of a core at 60 fps; drawcost.swift measures the games the same way)",
                 med, times.last!, med * 60 / 10))
    v.removeFromSuperview()
    check("taken off the bar: the timer stops", !v.isTicking)
    let f1 = v.framesDrawn
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    check("...and nothing is drawn any more", v.framesDrawn == f1)
    win.orderOut(nil)
}

// ============================================================ 8. stills at real size (2x pixels), magnified 3x nearest-neighbour
let shots: [(String, BreathPattern, Double)] = [
    ("lead-in: \"Get comfy…\"", .fourSevenEight, 0.6),
    ("4-7-8 in-breath (mid): air down the trachea", .fourSevenEight, 3.5),
    ("4-7-8 in-breath, nearly full", .fourSevenEight, 5.6),
    ("4-7-8 hold, full", .fourSevenEight, 9.2),
    ("4-7-8 out-breath (mid), warm air out", .fourSevenEight, 17.0),
    ("4-7-8 round 3, out-breath nearly empty", .fourSevenEight, 2 + 38 + 11 + 7.2),
    ("box: holding empty (round 2)", .box, 2 + 16 + 13.5),
    ("calm 5.5: in-breath", .calm, 2 + 11 + 3.0),
    ("calm 5.5: out-breath", .calm, 2 + 11 + 8.0),
]
func stillImage(_ p: BreathPattern, _ t: Double, width: CGFloat) -> NSBitmapImageRep {
    image(rigAt(p, t, width: width).view)
}
func pausedImage(width: CGFloat) -> NSBitmapImageRep {
    let r = rigAt(.fourSevenEight, 2 + 19 + 2.5, width: width)
    r.view.tap(atX: BreathLayout(width: width).lungsX)
    return image(r.view)
}
func doneImage(width: CGFloat, age: Double) -> NSBitmapImageRep {
    let r = rigAt(.calm, 2 + 44 + age, width: width)
    return image(r.view)
}
do {
    var rows: [(String, NSBitmapImageRep)] = []
    for w in [988, 572] as [CGFloat] {
        for s in shots { rows.append(("\(Int(w)) pt  " + s.0, stillImage(s.1, s.2, width: w))) }
        rows.append(("\(Int(w)) pt  paused (a tap)", pausedImage(width: w)))
        rows.append(("\(Int(w)) pt  \"Nice.\" (0.3 s): the mug relaxes, sparkles", doneImage(width: w, age: 0.3)))
        rows.append(("\(Int(w)) pt  \"Nice.\" settled: nothing moves, no timer", doneImage(width: w, age: 3)))
    }
    let mag: CGFloat = 3
    let rowH = 60 * mag + 34
    let sw = Int(988 * 2 * mag) + 40
    let (rep, g) = newSheet(sw, Int(rowH * CGFloat(rows.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, row) in rows.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(row.0, 20, y0 + 60 * mag + 8, size: 18)
        g.cgContext.draw(row.1.cgImage!, in: CGRect(x: 20, y: y0, width: CGFloat(row.1.pixelsWide) * mag, height: 60 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath)

    // the bar at exactly the pixels the Touch Bar shows (2x), unmagnified
    let real: [NSBitmapImageRep] = [stillImage(.fourSevenEight, 3.5, width: 988), stillImage(.fourSevenEight, 9.2, width: 988),
                                    stillImage(.fourSevenEight, 17.0, width: 988), doneImage(width: 988, age: 3),
                                    stillImage(.box, 2 + 16 + 13.5, width: 572), pausedImage(width: 572)]
    let (rr, rg) = newSheet(988 * 2 + 20, real.count * 70 + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = rg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rr.pixelsWide, height: rr.pixelsHigh).fill()
    for (i, im) in real.enumerated() {
        rg.cgContext.draw(im.cgImage!, in: CGRect(x: 10, y: CGFloat(rr.pixelsHigh) - CGFloat(i + 1) * 70, width: CGFloat(im.pixelsWide), height: 60))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rr, path("real"))

    // the lungs and the mug close up: real 2x pixels magnified 6x (empty, half, full, the out-breath, "Nice")
    let close: [(String, BreathPattern, Double)] = [("empty (lead-in)", .fourSevenEight, 1.0), ("half, air going in", .fourSevenEight, 4.0),
                                                   ("full (hold)", .fourSevenEight, 9.0), ("half, air going out", .fourSevenEight, 17.0)]
    var crops: [(String, CGImage, CGImage)] = []
    for c in close {
        let r = rigAt(c.1, c.2)
        let im = image(r.view).cgImage!
        let L = BreathLayout(width: 988)
        crops.append((c.0, im.cropping(to: CGRect(x: (L.lungsX - 40) * 2, y: 0, width: 160, height: 60))!,
                      im.cropping(to: CGRect(x: (L.mugX - 18) * 2, y: 0, width: 72, height: 60))!))
    }
    let d = doneImage(width: 988, age: 0.35).cgImage!
    let L = BreathLayout(width: 988)
    crops.append(("\"Nice.\"", d.cropping(to: CGRect(x: (L.lungsX - 40) * 2, y: 0, width: 160, height: 60))!,
                  d.cropping(to: CGRect(x: (L.mugX - 18) * 2, y: 0, width: 72, height: 60))!))
    let zoom: CGFloat = 6
    let cellW = (160 + 72 + 8) * zoom + 30
    let (cl, cg) = newSheet(Int(cellW * CGFloat(crops.count)) + 20, Int(60 * zoom) + 50)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: cl.pixelsWide, height: cl.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    for (i, c) in crops.enumerated() {
        let ox = 20 + CGFloat(i) * cellW
        cg.cgContext.draw(c.2, in: CGRect(x: ox, y: 10, width: 72 * zoom, height: 60 * zoom))
        cg.cgContext.draw(c.1, in: CGRect(x: ox + (72 + 8) * zoom, y: 10, width: 160 * zoom, height: 60 * zoom))
        label(c.0, ox, 60 * zoom + 20, size: 22)
    }
    NSGraphicsContext.restoreGraphicsState()
    save(cl, path("lungs"))
}

// ============================================================ 9. GIFs: two rounds of each rhythm, real 2x pixels
do {
    for (p, name) in [(BreathPattern.fourSevenEight, "478"), (.box, "box"), (.calm, "calm")] {
        let fps = 10.0
        let r = Rig(width: 988, pattern: p)
        r.view.begin()
        var frames: [CGImage] = []
        let length = BreathCoach.leadIn + 2 * p.cycle
        var t = 0.0
        while t < length {
            frames.append(image(r.view).cgImage!)
            r.run(1 / fps)
            t += 1 / fps
        }
        let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path(name, "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
        for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1 / fps]] as CFDictionary) }
        CGImageDestinationFinalize(dest)
        r.view.paused = true
        print("GIF \(name): \(frames.count) frames (\(Int(length)) s at \(Int(fps)) fps)")
    }
}

store.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath), -real.png, -lungs.png, -478.gif, -box.gif, -calm.gif")
if failures > 0 { exit(1) }
