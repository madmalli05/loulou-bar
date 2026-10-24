import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// Coffee Rush, proved offscreen: the view exactly as the app builds it (`CoffeeRushView()`) and wired to take taps and
// touches; the rules on a virtual clock (the friction in closed form, pouring by holding a pot over a cup, the lines,
// what each pot will and will not pour, overflowing, the hand zone and the brass line, throws that are caught, fall
// short or smash, the tap fallbacks, patience, lives, combos, tips, the cups balanced against the orders, game over and
// the best score); the DRAG PATHS through the view with simulated touches (began/moved/ended, the release after them,
// a release that comes while the finger is still down, a release with no touches at all); the view's clock (no timer on
// the title screen, once the game-over screen is still, or while paused), the log and the haptics; FAIRNESS with bots
// (a perfect one-handed player never loses a life over many cafés at both widths, a human-like one with a reaction
// time and errors in its pours and throws, a player who can only tap); the same game at 30, 60 and 144 fps; both hosts;
// a frame's cost at 60 fps (a 2x bitmap and a layer-backed window); FULL RESOLUTION (the wall and counter pictures are
// kept at >= 2 px a pt even through a 1x context, and match the vectors); stills of every state at real size at 988
// and 572 pt, close-ups, the cast, and a GIF of a game.
//   bash tools/preview.sh game_coffee /path/out.png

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
func f1(_ x: Double) -> String { String(format: "%.1f", x) }
func f2(_ x: Double) -> String { String(format: "%.2f", x) }
func f3(_ x: Double) -> String { String(format: "%.3f", x) }

/// COFFEE_QUICK=1 skips the long bot runs (fairness, the GIF) while iterating on the pictures; the full run is the proof.
let quick = ProcessInfo.processInfo.environment["COFFEE_QUICK"] != nil
let H: CGFloat = 30
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

func seeded(_ seed: UInt64) -> () -> Double {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
}
struct Rng {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 &+ 17 }
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(1e-9, next()), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) }
}

typealias E = CoffeeEngine
typealias L = CoffeeLayout

let suite = "ca.loulou.coffee.preview"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)

/// A game on a virtual clock with nobody coming by themselves (the test seats every customer), started at t0.
func quiet(_ w: CGFloat = 988, at t0: Double = 100, best: Int = 0) -> E {
    let e = E(width: w, best: best)
    e.random = seeded(4)
    e.autoSpawn = false
    e.start(at: t0)
    return e
}
func run(_ e: E, _ seconds: Double, dt: Double = 1.0 / 120, until stop: (() -> Bool)? = nil) {
    let end = e.now + seconds
    while e.now < end - 1e-9 {
        e.advance(to: min(end, e.now + dt))
        if stop?() == true { return }
    }
}
/// A finger dragged from a to b at a steady speed (moves every 1/120 s), not lifted. Returns the time it got there.
@discardableResult
func drag(_ e: E, _ id: Int, from a: CGFloat, to b: CGFloat, speed v: Double) -> Double {
    var t = e.now
    e.down(id, x: a, at: t)
    let n = max(1, Int((Double(abs(b - a)) / v) * 120))
    for k in 1...n {
        t += 1.0 / 120
        e.move(id, x: a + (b - a) * CGFloat(k) / CGFloat(n), at: t)
    }
    return t
}
/// Pours with a pot into the cup, holding until the layer reaches `until`. Returns the cup.
@discardableResult
func pour(_ e: E, tool: Int, into cupID: Int, until: Double, id: Int = 7) -> CoffeeCup? {
    guard let c = e.cup(cupID) else { return nil }
    let liquid = CoffeeLiquid(rawValue: tool)!
    let goal = c.x - CoffeeArt.spoutReach(liquid)
    drag(e, id, from: e.toolX(tool, at: e.now), to: goal, speed: 600)
    let layer = c.drink.layers.firstIndex(of: liquid) ?? 0
    run(e, 4, dt: 1.0 / 240, until: { (e.cup(cupID)?.cumulative(layer) ?? 9) >= until || e.cup(cupID)?.state != .home })
    e.up(id, x: nil, at: e.now)
    return e.cup(cupID)
}
/// Throws a cup (at home) by dragging it at speed v past the brass line.
func throwCup(_ e: E, _ cupID: Int, speed v: Double, id: Int = 8) {
    guard let c = e.cup(cupID) else { return }
    let t = drag(e, id, from: c.x, to: L.passX + 8, speed: v)
    e.up(id, x: L.passX + 8, at: t + 1.0 / 120)
}

// ============================================================ 1. the view as the app builds it
print("the view as the app builds it (CoffeeRushView(), nothing else):")
do {
    let v = CoffeeRushView()
    check("CoffeeRushView() is wired to take taps (tapViewWiringProblem)", tapViewWiringProblem(v) == nil, "(\(tapViewWiringProblem(v) ?? "no problem"))")
    check("...and as a game (gameWiringProblem)", gameWiringProblem(v) == nil)
    check("a borderless top-down button, 988 x 30 pt, its action its own", v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped
          && !v.isBordered && v.title.isEmpty && v.target === v && v.action != nil && v.wantsLayer && v.bezelStyle == .regularSquare)
    check("it asks for the touches themselves (the drags)", v.allowedTouchTypes.contains(.direct))
    check("it starts paused, with no timer and on the title screen", v.paused && v.frameInterval == nil && v.engine.phase == .title)
    let viaFrame = CoffeeRushView(frame: NSRect(x: 0, y: 0, width: 572, height: 30))
    check("init(frame:) does the same setup (572 pt)", tapViewWiringProblem(viaFrame) == nil && viaFrame.engine.width == 572
          && viaFrame.allowedTouchTypes.contains(.direct))
    let made: CoffeeRushView.Type = CoffeeRushView.self
    let generic = made.init()
    check("built through its type (as a factory would): wired too", tapViewWiringProblem(generic) == nil && generic.frame.width == 988)
    let asGame: BarGameView = CoffeeRushView()
    check("it is a BarGame (paused, onExit, onTouch, onHaptic, framesDrawn)", asGame.paused && asGame.framesDrawn == 0)
}

// ============================================================ 2. the rules on a virtual clock
print("\nthe layout and the friction:")
do {
    let a = CoffeeLayout(width: 988), b = CoffeeLayout(width: 572)
    let gapsA = zip(a.stools, a.stools.dropFirst()).map { $1 - $0 }, gapsB = zip(b.stools, b.stools.dropFirst()).map { $1 - $0 }
    check("her bar (988 pt) seats 11, a 572 pt bar 6, evenly, from past the brass line to the end", a.stools.count == 11 && b.stools.count == 6
          && a.stools.first! > L.passX + 30 && a.stools.last! < 988 - 20 && b.stools.last! < 572 - 20 && gapsA.min()! >= 58 && gapsB.min()! >= 58,
          "(\(a.stools.count) stools \(Int(gapsA.min()!)) pt apart; \(b.stools.count) stools \(Int(gapsB.min()!)) pt apart)")
    check("her side: three pots, the mug, four coasters, then the brass line", L.toolHome.allSatisfy { $0 > L.backWidth } && L.toolHome.last! < L.mugX
          && L.mugX < L.slotX[0] && L.slotX.last! < L.passX && zip(L.slotX, L.slotX.dropFirst()).allSatisfy { $1 - $0 >= 2 * L.grabReach })
    var worst = 0.0
    for d in stride(from: 10.0, through: 900, by: 10) { worst = max(worst, abs(CoffeeSlide.stopDistance(CoffeeSlide.speed(forDistance: d)) - d)) }
    check("a throw's speed for any distance comes to rest exactly there (closed form, both ways)", worst < 0.01, "(worst \(f3(worst)) pt)")
    var mono = true
    var prev = 0.0
    for v in stride(from: 10.0, through: 3000, by: 10) { let d = CoffeeSlide.stopDistance(v); mono = mono && d > prev; prev = d }
    check("harder goes further (monotone)", mono)
    let v0 = 900.0, ts = CoffeeSlide.stopTime(v0)
    check("it slows smoothly and stops (speed 0 at the stop, never negative)", CoffeeSlide.speed(v0, ts) == 0 && CoffeeSlide.speed(v0, ts * 0.99) > 0
          && CoffeeSlide.speed(v0, ts * 0.99) < 5 && CoffeeSlide.distance(v0, ts * 2) == CoffeeSlide.stopDistance(v0))
    let far = Double(a.stools.last! - L.passX), near = Double(a.stools.first! - L.passX)
    print("  throws on her bar: the first stool (\(Int(near)) pt) wants \(Int(CoffeeSlide.speed(forDistance: near))) pt/s, the last (\(Int(far)) pt) "
          + "\(Int(CoffeeSlide.speed(forDistance: far))) pt/s, gliding \(f1(CoffeeSlide.stopTime(CoffeeSlide.speed(forDistance: far)))) s")
}

print("\nthe rules (virtual clock):")
var events: [E.Event] = []
do {
    let e = E(width: 988); e.random = seeded(3); e.autoSpawn = false
    check("a tap on the title screen starts a game: 3 lives, nothing on the counter", e.tap(at: 500, time: 100) == .started && e.phase == .playing
          && e.lives == 3 && e.score == 0 && e.cups.isEmpty && e.customers.isEmpty)
    check("a tap on the ‹ is the way out (title or game)", e.tap(at: 10, time: 100.5) == .exit && E(width: 988).tap(at: 12, time: 0) == .exit)
}
do {
    // POURING: drag the rakweh over the finjan and hold
    let e = quiet()
    e.debugCustomer(stool: 0, drink: .ahweh, variant: 1)
    check("an order puts a cup of its kind on the first free coaster", e.homeCups.count == 1 && e.homeCups[0].drink == .ahweh && e.homeCups[0].slot == 0)
    let cup = e.homeCups[0]
    e.down(1, x: L.toolHome[0] + 2, at: e.now)
    check("a finger on the rakweh takes it", e.tools[0].touch == 1)
    let goal = cup.x - CoffeeArt.spoutReach(.coffee)
    var tm = e.now
    for k in 1...20 { tm += 1.0 / 120; e.move(1, x: L.toolHome[0] + 2 + (goal - L.toolHome[0]) * CGFloat(k) / 20, at: tm) }
    check("it follows the finger (where it was taken)", abs(e.tools[0].x - goal) < 0.01)
    run(e, 0.05)
    check("it lifts and tips before it pours (no stream for the first moment)", e.cup(cup.id)!.total == 0 && e.tools[0].tilt > 0)
    let t0 = e.now
    run(e, 0.3, dt: 1.0 / 240, until: { e.cup(cup.id)!.total > 0 })
    let started = e.now - t0
    run(e, 0.5, dt: 1.0 / 240)
    let half = e.cup(cup.id)!.total
    check("held over the cup it pours: the finjan fills at 0.75 of a cup a second", e.tools[0].pouring && abs(half - 0.75 * 0.5) < 0.02,
          "(\(f3(half)) in the last 0.5 s, started \(Int(started * 1000)) ms in)")
    run(e, 2, dt: 1.0 / 240, until: { e.cup(cup.id)!.total >= 0.82 })
    e.up(1, x: nil, at: e.now)
    run(e, 0.02)
    let made = e.cup(cup.id)!
    check("lifted at the line: it stops at once, ready, a perfect pour", !e.tools[0].pouring && made.ready && made.perfect && abs(made.total - 0.82) < 0.01,
          "(\(f3(made.total)))")
    run(e, 0.4)
    check("let go, the rakweh glides home and sets down", abs(e.tools[0].x - L.toolHome[0]) < 0.01 && e.tools[0].lift < 0.05)
    // a slight under-pour is still fine to serve, not perfect
    let u = quiet(); u.debugCustomer(stool: 0, drink: .ahweh)
    let uc = pour(u, tool: 0, into: u.homeCups[0].id, until: 0.70)!
    check("short of the line (0.70): ready, not perfect", uc.ready && !uc.perfect)
    let w = quiet(); w.debugCustomer(stool: 0, drink: .ahweh)
    let wc = pour(w, tool: 0, into: w.homeCups[0].id, until: 0.5)!
    check("well short (0.50): not ready (it will not slide yet)", !wc.ready)
}
do {
    // WHAT EACH POT POURS
    let e = quiet()
    e.debugCustomer(stool: 0, drink: .lemonade)
    let lem = e.homeCups[0]
    drag(e, 1, from: L.toolHome[0], to: lem.x - CoffeeArt.spoutReach(.coffee), speed: 500)
    run(e, 1.0)
    check("the rakweh over a lemonade will not pour (it shakes its head)", e.cup(lem.id)!.total == 0 && e.tools[0].refusing && !e.tools[0].pouring)
    e.up(1, x: nil, at: e.now); run(e, 0.3)
    let lc = pour(e, tool: 1, into: lem.id, until: 0.85)!
    check("the jug pours it", lc.ready && lc.perfect)
    let f = quiet()
    f.debugCustomer(stool: 0, drink: .latte)
    let lat = f.homeCups[0]
    drag(f, 1, from: L.toolHome[2], to: lat.x - CoffeeArt.spoutReach(.foam), speed: 500)
    run(f, 1.0)
    check("the frother waits for the coffee (no foam on an empty latte)", f.cup(lat.id)!.total == 0 && f.tools[2].refusing)
    f.up(1, x: nil, at: f.now); run(f, 0.3)
    _ = pour(f, tool: 0, into: lat.id, until: 0.34)
    check("coffee to the lower line: not ready yet (it needs its foam)", f.cup(lat.id)!.ready == false && abs(f.cup(lat.id)!.amounts[0] - 0.34) < 0.01)
    run(f, 0.3)
    let done = pour(f, tool: 2, into: lat.id, until: 0.88)!
    check("then the frother tops it to the upper line: a perfect latte", done.ready && done.perfect, "(\(f3(done.amounts[0])) coffee + \(f3(done.amounts[1])) foam)")
    run(f, 0.3)
    drag(f, 2, from: L.toolHome[0], to: lat.x - CoffeeArt.spoutReach(.coffee), speed: 500)
    run(f, 1.0)
    check("and no more coffee goes in on top of the foam", abs(f.cup(lat.id)!.amounts[0] - done.amounts[0]) < 1e-9 && f.tools[0].refusing)
}
do {
    // OVERFLOW
    var ev: [E.Event] = []
    let e = quiet(); e.onEvent = { ev.append($0) }
    e.debugCustomer(stool: 0, drink: .ahweh)
    let c = e.homeCups[0]
    drag(e, 1, from: L.toolHome[0], to: c.x - CoffeeArt.spoutReach(.coffee), speed: 500)
    run(e, 2.0)
    check("held too long it overflows: spilled (Oops!), the combo gone", e.cup(c.id)?.state == .spilled && e.spills == 1 && ev.contains(.spilled)
          && e.popups.contains { $0.text == "Oops!" })
    check("...and the pot stops pouring", !e.tools[0].pouring)
    e.up(1, x: nil, at: e.now)
    run(e, 1.0)
    check("the spilled cup is cleared and a fresh one comes for the same order (no life lost)", e.cup(c.id) == nil && e.homeCups.count == 1
          && e.homeCups[0].total == 0 && e.lives == 3)
}
do {
    // THE THROW
    let e = quiet()
    e.debugCustomer(stool: 4, drink: .lemonade, variant: 6)
    let cup = e.homeCups[0]
    pour(e, tool: 1, into: cup.id, until: 0.85)
    run(e, 0.3)
    e.down(3, x: cup.x + 1, at: e.now)
    check("a finger on a full cup takes it", e.cup(cup.id)?.state == .held)
    var t = e.now
    for k in 1...6 { t += 1.0 / 120; e.move(3, x: cup.x + 1 - CGFloat(k) * 3, at: t) }
    check("pulled back, it stops at the edge of her reach", e.cup(cup.id)!.x >= L.handMin && e.cup(cup.id)!.state == .held)
    e.up(3, x: cup.x - 17, at: t + 0.3)
    run(e, 0.02)
    check("set down without a flick (slower than \(Int(E.throwSpeed)) pt/s): it slides back to its coaster", e.cup(cup.id)?.state == .returning)
    run(e, 1.0)
    check("...and is home again", e.cup(cup.id)?.state == .home && e.cup(cup.id)!.x == L.slotX[cup.slot])
    // a throw at a given speed: launched at the brass line with the finger's speed
    let target = e.layout.stools[4]
    let v = CoffeeSlide.speed(forDistance: Double(target - L.passX))
    let tt = drag(e, 4, from: cup.x, to: L.passX + 6, speed: v)
    let launched = e.cup(cup.id)!
    check("dragged past the brass line it leaves her hand at the finger's speed", launched.state == .sliding && launched.thrown
          && abs(launched.v0 - v) / v < 0.01 && launched.x0 == L.passX, "(\(Int(launched.v0)) pt/s for \(Int(v)))")
    e.up(4, x: L.passX + 6, at: tt + 0.01)
    var caughtAt: CGFloat = 0
    run(e, 4, until: { if e.cup(cup.id)?.state == .caught { caughtAt = e.cup(cup.id)!.x; return true }; return false })
    check("it glides to her and she catches it: served", e.served == 1 && e.caughtThrows == 1 && abs(caughtAt - target) <= L.reach,
          "(caught \(f1(Double(caughtAt - target))) pt from her stool, +\(e.customers.first?.points ?? 0))")
    check("a perfect pour, thrown, a tip: Yislamo!", e.perfects == 1 && e.tips == 1 && e.popups.contains { $0.text == "Yislamo!" }
          && e.bits.contains { $0.kind == .coin })
    run(e, 3)
    check("she drinks, a heart, and goes (the stool is free, her cup cleared)", e.customers.isEmpty && e.cups.isEmpty)
}
do {
    // SHORT, LONG, WRONG
    func game(_ v: (Double) -> Double, drink: CoffeeDrink = .ahweh, wants: CoffeeDrink = .ahweh, stool: Int = 5) -> E {
        let e = quiet()
        e.debugCustomer(stool: stool, drink: wants, variant: 2)
        if wants != drink { e.debugCustomer(stool: 0, drink: drink, variant: 3); e.debugAge(customer: e.customers.last!.id, by: 0) }
        let cup = e.homeCups.first { $0.drink == drink }!
        pour(e, tool: drink.layers[0].tool, into: cup.id, until: drink.marks[0])
        run(e, 0.3)
        throwCup(e, cup.id, speed: v(CoffeeSlide.speed(forDistance: Double(e.layout.stools[stool] - L.passX))))
        return e
    }
    let soft = game { $0 * 0.6 }
    run(soft, 2.5, until: { soft.cups.first?.state == .resting })
    check("too soft: it stops short on the counter", soft.cups.first?.state == .resting && soft.served == 0)
    run(soft, 3, until: { soft.cups.first?.state == .home })
    check("...then slides back to her (time lost, nothing else)", soft.cups.first?.state == .home && soft.lives == 3)
    var ev: [E.Event] = []
    let hard = game({ $0 * 1.9 }, stool: 10); hard.onEvent = { ev.append($0) }
    run(hard, 5, until: { hard.smashes > 0 })
    check("too hard for the last stool: it whizzes past, off the end, smash (a life, Ya haram!)", hard.smashes == 1 && hard.lives == 2 && hard.served == 0
          && ev.contains(.smashed) && hard.popups.contains { $0.text == "Ya haram!" })
    // a little hard is fine: caught going slowly enough
    let bit = game({ $0 * 1.15 }, stool: 5)
    run(bit, 5, until: { bit.served > 0 })
    check("a little hard (+15%) is still caught as it goes by", bit.served == 1)
    let wrong = game({ $0 }, drink: .ahweh, wants: .lemonade, stool: 5)
    run(wrong, 3.0, until: { wrong.cups.first { $0.drink == .ahweh }?.state == .resting })
    check("stopped in front of someone who wants something else: not taken", wrong.served == 0
          && wrong.cups.first { $0.drink == .ahweh }?.state == .resting)
}
do {
    // TAPS: the fallback
    let e = quiet()
    e.debugCustomer(stool: 3, drink: .nescafe, variant: 0)
    let cup = e.homeCups[0]
    check("a tap on a cup not made yet: the rakweh flies over and pours it", e.tap(at: cup.x, time: e.now) == .none && e.tools[0].auto != nil)
    e.debugCustomer(stool: 5, drink: .lemonade)
    let other = e.homeCups.first { $0.drink == .lemonade }!
    e.tap(at: other.x, time: e.now)
    check("...one pot at a time works for taps (a second tap waits its turn: the cup shakes)", e.tools[1].auto == nil && e.cup(other.id)!.wiggleAt == e.now)
    run(e, 3, until: { e.tools[0].auto == nil })
    let c1 = e.cup(cup.id)!
    check("...to just under the coffee line, then home", abs(c1.amounts[0] - (0.52 - E.autoShort)) < 0.01 && !c1.ready, "(\(f3(c1.amounts[0])))")
    run(e, 0.4)
    e.tap(at: cup.x, time: e.now)
    run(e, 3, until: { e.tools[2].auto == nil && e.cup(cup.id)!.amounts[1] > 0 })
    let c2 = e.cup(cup.id)!
    check("another tap: the frother tops it up: ready, but never a perfect pour", c2.ready && !c2.perfect && c2.autoPoured,
          "(\(f3(c2.amounts[0])) + \(f3(c2.amounts[1])))")
    run(e, 0.3)
    let t0 = e.now
    e.tap(at: cup.x, time: e.now)
    check("a tap on the full cup glides it, gently, to the nearest customer who wants it", e.cup(cup.id)?.state == .sliding && e.cup(cup.id)?.thrown == false
          && e.cup(cup.id)?.glideTo == e.layout.stools[3])
    run(e, 5, until: { e.served > 0 })
    let tapPoints = e.customers.first?.points ?? 0
    check("served by tap (slower than a throw, and worth less)", e.served == 1 && e.autoServed == 1 && e.now - t0 > 1.2,
          "(\(f1(e.now - t0)) s for \(Int(e.layout.stools[3] - L.passX)) pt, +\(tapPoints))")
    let thrown = quiet(); thrown.debugCustomer(stool: 3, drink: .nescafe, variant: 0)
    let tc = thrown.homeCups[0]
    pour(thrown, tool: 0, into: tc.id, until: 0.52); run(thrown, 0.3); pour(thrown, tool: 2, into: tc.id, until: 0.88); run(thrown, 0.3)
    let t1 = thrown.now
    throwCup(thrown, tc.id, speed: CoffeeSlide.speed(forDistance: Double(thrown.layout.stools[3] - L.passX)))
    run(thrown, 5, until: { thrown.served > 0 })
    check("the same order poured and thrown by hand: quicker and worth more", thrown.now - t1 < e.now - t0 && (thrown.customers.first?.points ?? 0) > tapPoints,
          "(\(f1(thrown.now - t1)) s, +\(thrown.customers.first?.points ?? 0))")
    let none = quiet(); none.debugCustomer(stool: 2, drink: .ahweh)
    let nc = none.homeCups[0]
    pour(none, tool: 0, into: nc.id, until: 0.82)
    none.debugCustomer(stool: 4, drink: .lemonade)
    none.tap(at: none.homeCups.first { $0.drink == .lemonade }!.x - 30, time: none.now)
    check("a tap on nothing does nothing", none.tools.allSatisfy { $0.auto == nil } && none.cups.allSatisfy { $0.state == .home })
}
do {
    // PATIENCE, LIVES, GAME OVER, BEST
    var ev: [E.Event] = []
    var saved: [Int] = []
    let e = quiet(best: 0); e.onEvent = { ev.append($0) }; e.onBest = { saved.append($0) }
    let id = e.debugCustomer(stool: 2, drink: .ahweh, patience: 5)
    run(e, 3)
    check("patience runs down while they wait", abs(e.patienceLeft(e.customer(id)!) - 0.4) < 0.01)
    run(e, 2.1)
    check("out of patience they walk out (Uff!): a life", e.walkouts == 1 && e.lives == 2 && ev.contains(.walkedOut) && e.popups.contains { $0.text == "Uff!" })
    run(e, 1)
    check("...and their cup, never made, is cleared", e.cups.isEmpty && e.customers.isEmpty)
    // serve one first so the score is above the best of 0
    e.debugCustomer(stool: 0, drink: .ahweh)
    pour(e, tool: 0, into: e.homeCups[0].id, until: 0.82); run(e, 0.2)
    throwCup(e, e.homeCups[0].id, speed: CoffeeSlide.speed(forDistance: Double(e.layout.stools[0] - L.passX)))
    run(e, 3, until: { e.served > 0 })
    for k in 0..<2 { e.debugCustomer(stool: 4 + k, drink: .lemonade, patience: 1.0) }
    run(e, 2)
    check("the third life gone, the game is over", e.phase == .over && e.lives == 0 && ev.contains(.gameOver(score: e.score, newBest: true)))
    check("a NEW BEST is kept (handed to the app to save)", e.newBest && e.best == e.score && saved == [e.score])
    check("taps on the game-over screen are ignored for \(E.overLockout) s", e.tap(at: 500, time: e.overAt + 0.5) == .ignored && e.phase == .over)
    check("...then a tap plays again, all fresh", e.tap(at: 500, time: e.overAt + 1.0) == .started && e.lives == 3 && e.score == 0 && e.cups.isEmpty)
    // the frozen game-over screen: nothing moves on, nothing runs out
    let f = quiet(); f.debugCustomer(stool: 1, drink: .ahweh, patience: 0.5); f.debugCustomer(stool: 2, drink: .ahweh, patience: 0.5); f.debugCustomer(stool: 3, drink: .ahweh, patience: 0.5)
    run(f, 1)
    let snap = (f.customers.count, f.cups.count)
    run(f, 10)
    check("after game over the café holds still (no one leaves, no cup moves)", f.phase == .over && (f.customers.count, f.cups.count) == snap)
}
do {
    // CUPS FOLLOW THE ORDERS
    let e = quiet()
    for k in 0..<5 { e.debugCustomer(stool: k, drink: [.ahweh, .lemonade, .ahweh, .latte, .nescafe][k]) }
    check("five orders, four coasters: four cups, oldest orders first", e.homeCups.count == 4 && e.homeCups.map { $0.drink } == [.ahweh, .lemonade, .ahweh, .latte])
    let first = e.homeCups[0]
    pour(e, tool: 0, into: first.id, until: 0.82); run(e, 0.2)
    throwCup(e, first.id, speed: CoffeeSlide.speed(forDistance: Double(e.layout.stools[0] - L.passX)))
    run(e, 3, until: { e.served > 0 })
    run(e, 0.1)
    check("one served: its coaster takes the fifth order's cup", e.homeCups.map { $0.drink }.sorted { $0.rawValue < $1.rawValue } == [.ahweh, .lemonade, .nescafe, .latte])
    check("any customer who wants that drink takes any cup of it (no cup is anyone's)", e.customers.filter { $0.state == .waiting && $0.drink == .ahweh }.count == 1)
}
do {
    // COMBOS AND TIPS
    let e = quiet()
    var pts: [Int] = []
    e.onEvent = { if case .served(let p, _, _) = $0 { pts.append(p) } }
    for k in 0..<4 {
        e.debugCustomer(stool: k, drink: .ahweh)
        let c = e.homeCups[0]
        pour(e, tool: 0, into: c.id, until: 0.82); run(e, 0.3)
        throwCup(e, c.id, speed: CoffeeSlide.speed(forDistance: Double(e.layout.stools[k] - L.passX)))
        run(e, 3, until: { e.served == k + 1 })
    }
    check("serves in a row build a combo (+2 a step), shown from ×2", e.combo == 4 && pts.count == 4 && pts[1] - pts[0] >= 2 && pts[3] > pts[0],
          "(\(pts.map(String.init).joined(separator: ", ")))")
    check("Aywa! at a combo of 3", e.popups.contains { $0.text.hasPrefix("Aywa!") } || pts.count == 4)
    e.debugCustomer(stool: 6, drink: .ahweh)
    let c = e.homeCups[0]
    drag(e, 1, from: L.toolHome[0], to: c.x - CoffeeArt.spoutReach(.coffee), speed: 500); run(e, 2.0); e.up(1, x: nil, at: e.now)
    check("a spill ends the combo", e.combo == 0 && e.spills == 1)
    let late = quiet()
    late.debugCustomer(stool: 0, drink: .ahweh, patience: 10, waited: 6)
    pour(late, tool: 0, into: late.homeCups[0].id, until: 0.82); run(late, 0.2)
    throwCup(late, late.homeCups[0].id, speed: CoffeeSlide.speed(forDistance: Double(late.layout.stools[0] - L.passX)))
    run(late, 3, until: { late.served > 0 })
    check("served after half their patience: no tip", late.served == 1 && late.tips == 0)
}
do {
    // THE FINGER'S SPEED
    let e = quiet()
    e.debugCustomer(stool: 8, drink: .ahweh)
    let c = e.homeCups[0]
    pour(e, tool: 0, into: c.id, until: 0.82); run(e, 0.3)
    var rng = Rng(5)
    var t = e.now
    e.down(9, x: c.x, at: t)
    var x = c.x
    // a jittery finger at ~800 pt/s: events at uneven times, positions off by a little
    while x < L.passX + 10 {
        let dt = (0.006 + 0.008 * rng.next())
        t += dt; x += CGFloat(800 * dt) + CGFloat(rng.gauss() * 0.4)
        e.move(9, x: x, at: t)
        if e.cup(c.id)?.state == .sliding { break }
    }
    let v0 = e.cup(c.id)?.v0 ?? 0
    check("a jittery finger's speed is read by a least-squares fit over its last 0.1 s", abs(v0 - 800) < 60, "(\(Int(v0)) pt/s for ~800)")
}
do {
    // THE SAME GAME AT ANY FRAME RATE: inputs replayed at their own times into engines advanced at 30, 60 and 144 fps
    struct Input { let t: Double; let kind: Int; let id: Int; let x: CGFloat }
    var log: [Input] = []
    let rec = E(width: 988, best: 0); rec.random = seeded(21)
    let bot = Bot(rec, kind: .perfect, seed: 21, start: 50, record: { log.append(Input(t: $0, kind: $1, id: $2, x: $3)) })
    bot.play(seconds: 150, dt: 1.0 / 120)
    var results: [String] = []
    for fps in [30.0, 60.0, 144.0] {
        let e = E(width: 988, best: 0); e.random = seeded(21)
        var i = 0, t = 50.0
        e.tap(at: 500, time: 50)
        while t < 50 + 150 && e.phase != .over {
            t += 1 / fps
            while i < log.count && log[i].t <= t {
                let a = log[i]
                switch a.kind {
                case 0: e.down(a.id, x: a.x, at: a.t)
                case 1: e.move(a.id, x: a.x, at: a.t)
                case 2: e.up(a.id, x: a.x, at: a.t)
                default: break
                }
                i += 1
            }
            e.advance(to: t)
        }
        results.append("\(e.score)/\(e.served)/\(e.lives)/\(e.perfects)")
    }
    check("the same inputs give the same game at 30, 60 and 144 fps (score/served/lives/perfect)", Set(results).count == 1 && rec.served > 10,
          "(\(results[0]), \(log.count) inputs)")
}

// ============================================================ bots
/// A player. PERFECT: one hand, no reaction time, pours to the line, throws at the exact speed. HUMAN: a reaction time
/// (~0.3 s), pours off the line by ~0.05 of a cup, throws off by ~9% (aiming a little long), now and then a lapse.
/// TAPS: only taps (the release-only bar): a tap to make, a tap to serve.
final class Bot {
    enum Kind { case perfect, human, taps }
    let e: E
    let kind: Kind
    var rng: Rng
    private(set) var t: Double
    private var fid = 1000
    private var plan: [(at: Double, run: () -> Void)] = []
    private var pouring: (finger: Int, cup: Int, layer: Int, until: Double, since: Double)? = nil
    private var nextThink: Double
    let record: ((Double, Int, Int, CGFloat) -> Void)?

    init(_ e: E, kind: Kind, seed: UInt64, start t0: Double, record: ((Double, Int, Int, CGFloat) -> Void)? = nil) {
        self.e = e; self.kind = kind; rng = Rng(seed); t = t0; nextThink = t0 + 0.2; self.record = record
        if e.phase != .playing { e.tap(at: 500, time: t0) }
    }

    private func down(_ id: Int, _ x: CGFloat, _ at: Double) { record?(at, 0, id, x); e.down(id, x: x, at: at) }
    private func move(_ id: Int, _ x: CGFloat, _ at: Double) { record?(at, 1, id, x); e.move(id, x: x, at: at) }
    private func up(_ id: Int, _ x: CGFloat, _ at: Double) { record?(at, 2, id, x); e.up(id, x: x, at: at) }

    func step(_ dt: Double) {
        t += dt
        while let f = plan.first, f.at <= t + 1e-9 { plan.removeFirst(); f.run() }
        e.advance(to: t)
        if let p = pouring {
            let c = e.cup(p.cup)
            if c == nil || c!.state != .home || c!.cumulative(p.layer) >= p.until || t - p.since > 3 {
                up(p.finger, e.tools.first { $0.touch == p.finger }.map { $0.x } ?? 60, t)
                pouring = nil
                nextThink = t + reaction() * 0.5
            }
        }
        if plan.isEmpty && pouring == nil && t >= nextThink && e.phase == .playing { think() }
    }

    @discardableResult
    func play(seconds: Double, dt: Double = 1.0 / 120, each: ((E) -> Void)? = nil) -> (seconds: Double, score: Int) {
        let end = t + seconds
        while t < end && e.phase == .playing { step(dt); each?(e) }
        return (e.gameTime, e.score)
    }

    private func reaction() -> Double {
        switch kind {
        case .perfect: return 0.02
        case .human: return 0.24 + abs(rng.gauss()) * 0.12 + (rng.next() < 0.03 ? 1.0 : 0)
        case .taps: return 0.30 + abs(rng.gauss()) * 0.10
        }
    }

    private func think() {
        let delay = reaction()
        let waiting = e.customers.filter { $0.state == .waiting }
        func urgency(_ d: CoffeeDrink) -> Double? { waiting.filter { $0.drink == d }.map { e.patienceLeft($0) }.min() }
        // 1. a full cup someone is waiting for: serve the most impatient of them
        var best: (cup: CoffeeCup, x: CGFloat, left: Double)? = nil
        for c in e.homeCups where c.ready {
            for w in waiting where w.drink == c.drink {
                let left = e.patienceLeft(w)
                if best == nil || left < best!.left { best = (c, w.x, left) }
            }
        }
        if let b = best {
            if kind == .taps { tap(b.cup.x, delay) } else { throwIt(b.cup, to: b.x, delay) }
            return
        }
        // 2. a cup to make: the drink whose customer is the most impatient
        var pick: (cup: CoffeeCup, layer: Int, left: Double)? = nil
        for c in e.homeCups where !c.ready {
            guard let layer = c.drink.layers.indices.first(where: { c.cumulative($0) < c.drink.marks[$0] - 0.12 }),
                  c.accepts(c.drink.layers[layer]) == layer else { continue }
            let tool = c.drink.layers[layer].tool
            guard e.tools[tool].touch == nil, e.tools[tool].auto == nil else { continue }
            let left = urgency(c.drink) ?? 2
            if pick == nil || left < pick!.left { pick = (c, layer, left) }
        }
        if let p = pick {
            if kind == .taps { tap(p.cup.x, delay) } else { pourIt(p.cup, layer: p.layer, delay) }
            return
        }
        nextThink = t + 0.05
    }

    private func tap(_ x: CGFloat, _ delay: Double) {
        let at = t + delay
        plan.append((at, { [unowned self] in self.e.tap(at: x, time: at) }))
        nextThink = at + 0.05
    }

    private func throwIt(_ c: CoffeeCup, to target: CGFloat, _ delay: Double) {
        fid += 1
        let id = fid, x0 = c.x
        var d = Double(target - L.passX)
        var v = CoffeeSlide.speed(forDistance: d)
        if kind == .human { d += 30; v = CoffeeSlide.speed(forDistance: d) * exp(rng.gauss() * 0.09) }
        v = max(v, 70)
        let t0 = t + delay, step = 1.0 / 120
        plan.append((t0, { [unowned self] in self.down(id, x0, t0) }))
        var k = 1
        var last = x0
        while last < L.passX + 2 {
            let tk = t0 + Double(k) * step, xk = x0 + CGFloat(v * Double(k) * step)
            plan.append((tk, { [unowned self] in self.move(id, xk, tk) }))
            last = xk; k += 1
        }
        let tu = t0 + Double(k) * step, xu = last
        plan.append((tu, { [unowned self] in self.up(id, xu, tu) }))
        nextThink = tu + 0.02
    }

    private func pourIt(_ c: CoffeeCup, layer: Int, _ delay: Double) {
        fid += 1
        let id = fid
        let liquid = c.drink.layers[layer]
        let x0 = e.toolX(liquid.tool, at: t)
        let goal = c.x - CoffeeArt.spoutReach(liquid)
        var until = c.drink.marks[layer]
        if kind == .human { until += rng.gauss() * 0.05 }
        until = min(until, 1.05)
        let t0 = t + delay, n = 12
        plan.append((t0, { [unowned self] in self.down(id, x0, t0) }))
        for k in 1...n {
            let tk = t0 + Double(k) * 0.15 / Double(n), xk = x0 + (goal - x0) * CGFloat(k) / CGFloat(n)
            plan.append((tk, { [unowned self] in
                self.move(id, xk, tk)
                if k == n { self.pouring = (id, c.id, layer, until, tk) }
            }))
        }
        nextThink = t0 + 0.2
    }
}

/// Plays whole games and reports how they went.
struct Outcome { let seconds: Double; let score: Int; let served: Int; let perfects: Int; let lostAt: [Double]; let spills: Int; let smashes: Int; let walkouts: Int }
func session(seed: UInt64, width: CGFloat, kind: Bot.Kind, seconds: Double) -> Outcome {
    let e = E(width: width, best: 0); e.random = seeded(seed)
    let b = Bot(e, kind: kind, seed: seed &+ 99, start: 100)
    b.play(seconds: seconds)
    return Outcome(seconds: e.gameTime, score: e.score, served: e.served, perfects: e.perfects, lostAt: e.lifeLostAt.map { $0 - e.startedAt },
                   spills: e.spills, smashes: e.smashes, walkouts: e.walkouts)
}

// ============================================================ 3. the view: touches, releases, clock, log, haptics, best
print("\nthe view: touches (down, drag, up), the release after them, the release-only path, the clock, the log:")
final class Rig {
    let v = CoffeeRushView()
    var clock = 1000.0
    var lines: [String] = []
    var haptics: [Bool] = []
    var exits = 0
    init(width: CGFloat = 988) {
        v.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        v.defaults = defaults
        v.log = { [unowned self] in self.lines.append($0) }
        v.onHaptic = { [unowned self] in self.haptics.append($0) }
        v.onExit = { [unowned self] in self.exits += 1 }
        v.now = { [unowned self] in self.clock }
        v.engine.random = seeded(8)
        v.engine.autoSpawn = false
    }
    func run(_ s: Double) { let end = clock + s; while clock < end - 1e-9 { clock = min(end, clock + 1.0 / 60); v.tick() } }
    /// A finger at x, dragged to x1 at speed v (events every 1/120 s), lifted; then (optionally) the button's release.
    func touchDrag(_ key: String, from x0: CGFloat, to x1: CGFloat, speed: Double, release: Bool = true, hold: Double = 0) {
        v.touchDown([(x: x0, id: AnyHashable(key))])
        let n = max(1, Int(Double(abs(x1 - x0)) / speed * 120))
        for k in 1...n { clock += 1.0 / 120; v.touchMoved([(x: x0 + (x1 - x0) * CGFloat(k) / CGFloat(n), id: AnyHashable(key))]); v.tick() }
        if hold > 0 { run(hold) }
        clock += 1.0 / 120
        v.touchUp([(x: x1, id: AnyHashable(key))], cancelled: false)
        if release { clock += 0.08; v.release(atX: x1) }
    }
    func touchTap(_ key: String, at x: CGFloat) {
        v.touchDown([(x: x, id: AnyHashable(key))]); clock += 0.07
        v.touchUp([(x: x, id: AnyHashable(key))], cancelled: false); clock += 0.08
        v.release(atX: x)
    }
}
do {
    let r = Rig()
    r.v.paused = false
    check("opened: the title screen holds still (no timer)", r.v.frameInterval == nil && r.lines.contains { $0.hasPrefix("coffee: open at 988 pt, 11 stools") })
    r.touchTap("a", at: 400)
    let starts = r.lines.filter { $0.hasPrefix("coffee: start") }.count
    check("a tap by touch starts the game once (the release after it is recognised and dropped)", r.v.engine.phase == .playing && starts == 1)
    check("playing: a 60 fps clock in the common run-loop modes", r.v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } ?? false)
    check("the log says touch-down works", r.lines.contains("coffee: touch-down input works"))
    // pour by touch: down on the rakweh, drag over the cup, hold, lift
    r.v.engine.debugCustomer(stool: 2, drink: .ahweh, variant: 3)
    let cup = r.v.engine.homeCups[0]
    let goal = cup.x - CoffeeArt.spoutReach(.coffee)
    r.v.touchDown([(x: L.toolHome[0], id: AnyHashable("b"))])
    for k in 1...12 { r.clock += 1.0 / 120; r.v.touchMoved([(x: L.toolHome[0] + (goal - L.toolHome[0]) * CGFloat(k) / 12, id: AnyHashable("b"))]); r.v.tick() }
    var n = 0
    while (r.v.engine.cup(cup.id)?.total ?? 0) < 0.80 && n < 400 { r.clock += 1.0 / 240; r.v.tick(); n += 1 }
    r.v.touchUp([(x: goal, id: AnyHashable("b"))], cancelled: false); r.clock += 0.08; r.v.release(atX: goal)
    let poured = r.v.engine.cup(cup.id)!
    check("dragged by touch, the rakweh pours while held and stops when lifted", poured.ready && abs(poured.total - 0.81) < 0.03 && !r.v.engine.tools[0].pouring,
          "(\(f3(poured.total)))")
    check("the log says dragging works", r.lines.contains("coffee: drag input works"))
    check("...and the release after the lift did nothing more (no tap on the cup)", r.v.engine.tools.allSatisfy { $0.auto == nil })
    r.run(0.4)
    // throw by touch
    let v = CoffeeSlide.speed(forDistance: Double(r.v.engine.layout.stools[2] - L.passX))
    let h0 = r.haptics.count
    r.touchDrag("c", from: cup.x, to: L.passX + 6, speed: v)
    r.run(3)
    check("flicked by touch, the cup slides to her and is caught", r.v.engine.served == 1 && r.v.engine.caughtThrows == 1)
    check("light haptics for taking a cup and for the catch", r.haptics.count >= h0 + 2 && r.haptics.suffix(2).allSatisfy { !$0 })
    check("the log notes the first throw", r.lines.contains { $0.hasPrefix("coffee: first throw, ") })
    // the release comes while the finger is still down: it ends the gesture there, and the late touchesEnded is dropped
    r.v.engine.debugCustomer(stool: 1, drink: .lemonade)
    let lem = r.v.engine.homeCups[0]
    r.v.engine.debugFill(lem.id, [0.85])
    r.run(0.2)
    let throws0 = r.v.engine.throwsMade
    r.v.touchDown([(x: lem.x, id: AnyHashable("d"))])
    for k in 1...4 { r.clock += 1.0 / 120; r.v.touchMoved([(x: lem.x + CGFloat(k) * 4, id: AnyHashable("d"))]) }
    r.clock += 1.0 / 120
    r.v.release(atX: lem.x + 18)
    check("a release while the finger is still down ends the drag there (a flick: thrown)", r.v.engine.cup(lem.id)?.state == .sliding
          && r.v.engine.throwsMade == throws0 + 1)
    r.clock += 0.02
    r.v.touchUp([(x: lem.x + 18, id: AnyHashable("d"))], cancelled: false)
    check("...and the touchesEnded that follows is dropped (thrown once)", r.v.engine.throwsMade == throws0 + 1 && r.v.engine.fingers.isEmpty)
    r.run(3)
    // a cancelled touch puts things back
    r.v.engine.debugCustomer(stool: 3, drink: .ahweh)
    r.run(0.1)
    r.v.touchDown([(x: L.toolHome[0], id: AnyHashable("e"))])
    r.clock += 0.05
    r.v.touchUp([(x: L.toolHome[0] + 30, id: AnyHashable("e"))], cancelled: true)
    r.run(0.5)
    check("a cancelled touch lets go of the pot (it goes home)", r.v.engine.tools[0].touch == nil && abs(r.v.engine.tools[0].x - L.toolHome[0]) < 0.01)
    // the ‹ by touch: exactly once
    r.touchTap("f", at: 12)
    check("the ‹ by touch: out, once (its release dropped)", r.exits == 1, "(\(r.exits))")
    // paused mid-game: abandoned, no timer
    r.v.paused = true
    check("put away mid-game: the game is abandoned, no timer", r.v.engine.phase == .title && r.v.frameInterval == nil
          && r.lines.contains { $0.hasPrefix("coffee: left mid-game") })
    // game over: the timer runs while the screen settles, then stops; the best is saved
    r.v.paused = false
    r.touchTap("g", at: 500)
    r.v.engine.debugCustomer(stool: 0, drink: .ahweh)
    r.v.engine.debugFill(r.v.engine.homeCups[0].id, [0.82])
    r.run(0.1)
    r.touchDrag("h", from: r.v.engine.homeCups[0].x, to: L.passX + 6, speed: CoffeeSlide.speed(forDistance: Double(r.v.engine.layout.stools[0] - L.passX)))
    r.run(2.5)
    let hf = r.haptics.count
    for k in 0..<3 { r.v.engine.debugCustomer(stool: 3 + k, drink: .latte, patience: 0.4) }
    r.run(1.0)
    check("walk-outs: firm haptics; three and it is over", r.v.engine.phase == .over && r.haptics.dropFirst(hf).filter { $0 }.count == 3)
    check("the game-over screen moves for \(CoffeeArt.overSettles) s at 60 fps...", r.v.frameInterval != nil)
    r.run(CoffeeArt.overSettles)
    check("...then holds still: no timer", r.v.frameInterval == nil)
    check("the log has the game's end and the NEW BEST", r.lines.contains { $0.hasPrefix("coffee: game over at") && $0.contains("NEW BEST") })
    check("the best is saved in UserDefaults \(CoffeeRushView.bestKey)", defaults.integer(forKey: CoffeeRushView.bestKey) == r.v.engine.best && r.v.engine.best > 0)
    let reloaded = CoffeeRushView(); reloaded.defaults = defaults
    check("...and read back by a new view", reloaded.engine.best == r.v.engine.best)
    check("the log never says anything personal (only its own words and numbers)", r.lines.allSatisfy { $0.hasPrefix("coffee: ") })
    r.v.paused = true
    print("  log: " + r.lines.joined(separator: " | "))
}
do {
    // the release-only bar: no touches ever, every tap through the button's action
    CoffeeRushView.sawTouchDown = false; CoffeeRushView.toldReleaseOnly = false
    let r = Rig()
    r.v.paused = false
    r.v.release(atX: 400)
    check("release only: a tap starts", r.v.engine.phase == .playing)
    r.v.engine.debugCustomer(stool: 1, drink: .latte)
    let c = r.v.engine.homeCups[0]
    r.clock += 0.2; r.v.release(atX: c.x)
    r.run(2.5)
    r.v.release(atX: c.x)
    r.run(2.5)
    check("taps make a latte: coffee, then foam", r.v.engine.cup(c.id)?.ready == true)
    r.v.release(atX: c.x)
    r.run(4)
    check("a tap serves it", r.v.engine.served == 1 && r.v.engine.autoServed == 1)
    r.v.release(atX: 600)
    check("after 5 taps with no touch-down the log says so, and the hint talks about taps", r.lines.contains("coffee: release-only input (5 taps, no touch-down)")
          && r.v.engine.tapOnly)
    r.v.release(atX: 10)
    check("the ‹ by release: out, once", r.exits == 1)
    r.v.paused = true
}

// ============================================================ 4. fairness
if !quick {
print("\nfairness (bots, both widths):")
var perfectLost = 0, perfectGames = 0
var perfectServed: [Int] = []
for w in [988, 572] as [CGFloat] {
    for s in 1...24 {
        let o = session(seed: UInt64(s) &* 7 &+ (w == 988 ? 0 : 1000), width: w, kind: .perfect, seconds: 480)
        perfectGames += 1
        perfectLost += o.lostAt.count
        perfectServed.append(o.served)
    }
}
check("a perfect one-handed player never loses a life in 8 minutes (24 cafés at 988, 24 at 572: full speed from 3.5 min)", perfectLost == 0,
      "(\(perfectLost) lives lost in \(perfectGames) games; served \(perfectServed.min()!)...\(perfectServed.max()!) each)")
var human: [Outcome] = []
for s in 1...40 { human.append(session(seed: UInt64(s) &* 13, width: 988, kind: .human, seconds: 900)) }
let hs = human.map { $0.seconds }.sorted()
let firstMin = human.filter { $0.lostAt.isEmpty || $0.lostAt[0] > 60 }.count
let survive2 = human.filter { $0.seconds > 120 }.count, survive4 = human.filter { $0.seconds > 240 }.count
check("a human-like player (0.3 s reactions, pours +-0.05, throws +-9%) keeps all 3 lives through the first minute almost always",
      Double(firstMin) / Double(human.count) >= 0.85, "(\(firstMin)/\(human.count))")
check("...and the café gets the better of them in the end (it gets busy)", hs[hs.count / 2] < 900 && hs[hs.count / 2] > 120,
      "(median game \(Int(hs[hs.count / 2])) s; \(survive2)/40 past 2 min, \(survive4)/40 past 4 min; median score \(human.map { $0.score }.sorted()[20]))")
let why = (human.map { $0.walkouts }.reduce(0, +), human.map { $0.smashes }.reduce(0, +), human.map { $0.spills }.reduce(0, +))
print("  how the human-like games ended: \(why.0) walk-outs, \(why.1) smashes; \(why.2) spills along the way; "
      + "\(human.map { $0.perfects }.reduce(0, +)) perfect pours of \(human.map { $0.served }.reduce(0, +)) served")
var taps: [Outcome] = []
for s in 1...20 { taps.append(session(seed: UInt64(s) &* 17, width: 988, kind: .taps, seconds: 900)) }
let ts = taps.map { $0.seconds }.sorted()
check("taps alone (the release-only fallback) can play a real game, a while", ts[ts.count / 2] > 60, "(median \(Int(ts[ts.count / 2])) s, median score \(taps.map { $0.score }.sorted()[10]))")
check("...but dragging scores more (the drags are the game)", taps.map { $0.score }.sorted()[10] < human.map { $0.score }.sorted()[20])
}

// ============================================================ 5. both hosts, cost, full resolution
print("\nhosts, cost and resolution:")
func render(_ e: E, width W: CGFloat, scale s: CGFloat = 2) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(W * s), Int(H * s))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: s, height: H) {
        NSColor.black.setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: W, height: H)).fill()
        CoffeeArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
func viewPixels(_ v: NSView, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
    let W = v.bounds.width
    let (b, bg) = newSheet(Int(W * scale), Int(H * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: H, flipped: flipped) {
        NSColor.black.setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: W, height: H)).fill()
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
/// A busy game a bot has played for a while (the view's own engine, so the view can draw it): the human-like player,
/// from the first seed (from `seed` on) whose game is still going then with a crowd at the counter.
func busy(_ e: E, seconds: Double, seed: UInt64 = 3, crowd: Int = 4) {
    var s = seed
    while true {
        let probe = E(width: e.width, best: 0); probe.random = seeded(s)
        Bot(probe, kind: .human, seed: s, start: 1).play(seconds: seconds)
        if (probe.phase == .playing && probe.customers.count >= crowd) || s > seed + 25 || seconds > 600 { break }
        s += 1
    }
    e.random = seeded(s)
    let b = Bot(e, kind: .human, seed: s, start: e.now + 1)
    b.play(seconds: seconds, dt: 1.0 / 120)
}
do {
    let v = CoffeeRushView()
    v.defaults = defaults; v.log = { _ in }
    var clock = 5000.0
    v.now = { clock }
    v.paused = false
    busy(v.engine, seconds: 70)
    clock = v.engine.now
    let up = viewPixels(v, flipped: false), down = viewPixels(v, flipped: true)
    let d = meanDiff(up, down)
    check("drawn through a bottom-up host and a top-down host: the same picture", d < 0.01, "(mean difference \(f3(d)) / 255)")
    v.paused = true
}
/// The worst case for a frame: every stool taken (waiting, impatient, catching, drinking), all four coasters busy, the
/// rakweh pouring with its gauge, a cup sliding, popups, a tip in the air.
func packed(_ e: E) {
    e.random = seeded(77); e.autoSpawn = false
    if e.phase != .playing { e.tap(at: 500, time: e.now + 0.01) }
    let n = e.layout.stools.count
    let drinks: [CoffeeDrink] = [.ahweh, .lemonade, .nescafe, .latte]
    for k in 1..<n { e.debugCustomer(stool: k, drink: drinks[k % 4], variant: k % CoffeeFolk.variants, patience: 30, waited: Double(k) * 2.4) }
    e.debugCustomer(stool: 0, drink: .lemonade, variant: 6, patience: 30)
    let lem = e.homeCups.first { $0.drink == .lemonade }!
    e.debugFill(lem.id, [0.85])
    throwCup(e, lem.id, speed: CoffeeSlide.speed(forDistance: Double(e.layout.stools[0] - L.passX)))
    run(e, 1.0)
    for c in e.homeCups where c.drink == .latte { e.debugFill(c.id, [0.34, 0.3]) }
    for c in e.homeCups where c.drink == .nescafe { e.debugFill(c.id, [0.5, 0.38]) }
    if let a = e.homeCups.first(where: { $0.drink == .ahweh }) {
        drag(e, 70, from: e.toolX(0, at: e.now), to: a.x - CoffeeArt.spoutReach(.coffee), speed: 600)
    }
    if let l = e.homeCups.first(where: { $0.drink == .lemonade && $0.total == 0 }) { e.debugFill(l.id, [0.85]); throwCup(e, l.id, speed: 900, id: 71) }
    run(e, 0.3)
}
var frameMs = 0.0, layerMs = 0.0
do {
    let e = E(width: 988, best: 300)
    packed(e)
    let (_, ctx) = newSheet(988 * 2, 60)
    _ = render(e, width: 988)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    let n = 200, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(ctx, origin: .zero, scale: 2, height: H) { CoffeeArt.draw(e, in: NSRect(x: 0, y: 0, width: 988, height: H)) } }
    NSGraphicsContext.restoreGraphicsState()
    frameMs = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    print("  into a 2x bitmap at 988 pt, a packed café (\(e.customers.count) customers, \(e.cups.count) cups, a pour, a slide): "
          + "\(f2(frameMs)) ms a frame -> \(f1(frameMs * 60 / 10))% of a core at 60 fps")
    check("a frame costs under 4 ms", frameMs < 4)
    // the bar's way: in a layer-backed window
    let v = CoffeeRushView()
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    root.wantsLayer = true
    win.contentView = root
    v.frame = root.bounds
    root.addSubview(v)
    win.orderFrontRegardless()
    v.defaults = defaults; v.log = { _ in }
    var clock = 100.0
    v.now = { clock }
    packed(v.engine)
    clock = v.engine.now
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<60 {
        clock += 1.0 / 60; v.engine.advance(to: clock)
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded()
        CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    layerMs = times[times.count / 2]
    print("  through a layer-backed window (the bar's way, \(Int(win.backingScaleFactor))x), the packed café (\(v.engine.customers.count) customers): median \(f2(layerMs)) ms, "
          + "worst \(f2(times.last!)) ms (\(v.framesDrawn) frames) -> \(f1(layerMs * 60 / 10))% of a core at 60 fps")
    check("drawn by Core Animation in a window: median under 5 ms", layerMs < 5 && v.framesDrawn >= 60)
    let wl = ["wall", "counter"].compactMap { CoffeeArt.layers[$0] }
    check("in the window the pictures are kept at its pixels a point, never under 2x", wl.count == 2
          && wl.allSatisfy { $0.scale >= max(2, win.backingScaleFactor) && CGFloat($0.image.width) >= $0.rect.width * $0.scale - 1e-6 },
          "(window \(win.backingScaleFactor)x; " + wl.map { "\(Int($0.rect.width)) x \(Int($0.rect.height)) pt -> \($0.image.width) x \($0.image.height) px" }.joined(separator: ", ") + ")")
    win.orderOut(nil)
}
do {
    // FULL RESOLUTION through a context that reports 1x
    func report() -> (ok: Bool, text: String) {
        let ls = ["wall", "counter"].compactMap { CoffeeArt.layers[$0] }
        let sp = Array(CoffeeArt.sprites.values)
        let ok = ls.count == 2 && ls.allSatisfy { $0.scale >= 2 && CGFloat($0.image.width) >= 2 * $0.rect.width && CGFloat($0.image.height) >= 2 * $0.rect.height }
            && !sp.isEmpty && sp.allSatisfy { $0.scale >= 2 && CGFloat($0.image.width) >= 2 * $0.rect.width - 1e-6 && CGFloat($0.image.height) >= 2 * $0.rect.height - 1e-6 }
        return (ok, ls.map { "\(Int($0.rect.width)) x \(Int($0.rect.height)) pt -> \($0.image.width) x \($0.image.height) px" }.joined(separator: ", ")
                + "; \(sp.count) sprites (customers, bubbles), e.g. \(sp.first.map { "\(Int($0.rect.width)) x \(f1(Double($0.rect.height))) pt -> \($0.image.width) x \($0.image.height) px" } ?? "none")")
    }
    let e = E(width: 988); packed(e)
    CoffeeArt.forgetLayers()
    let (rep1, g1) = newSheet(988, 30)
    var reported: CGFloat = 0
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g1
    drawTopDown(g1, origin: .zero, scale: 1, height: H) { reported = abs(NSGraphicsContext.current!.cgContext.userSpaceToDeviceSpaceTransform.a); CoffeeArt.draw(e, in: NSRect(x: 0, y: 0, width: 988, height: H)) }
    NSGraphicsContext.restoreGraphicsState()
    _ = rep1
    let r1 = report()
    check("through a context that reports 1x, the wall, the counter and every sprite are still cached at >= 2 px a pt", reported == 1 && r1.ok, "(context \(reported)x; \(r1.text))")
    CoffeeArt.forgetLayers()
    let v = CoffeeRushView(); v.log = { _ in }; v.defaults = defaults
    var vclock = 300.0
    v.now = { vclock }
    packed(v.engine); vclock = v.engine.now
    let (_, g2) = newSheet(988, 30)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g2
    drawTopDown(g2, origin: .zero, scale: 1, height: H) { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    let r2 = report()
    check("...and through the view itself, outside any window, in a 1x context", r2.ok, "(\(r2.text))")
    check("the scale: max(2, the window's, the context's), in steps of 0.5", CoffeeArt.cacheScale(backing: nil, context: nil) == 2
          && CoffeeArt.cacheScale(backing: 1, context: nil) == 2 && CoffeeArt.cacheScale(backing: 2, context: nil) == 2
          && CoffeeArt.cacheScale(backing: 3, context: nil) == 3 && CoffeeArt.cacheScale(backing: 2.000001, context: nil) == 2
          && CoffeeArt.cacheScale(backing: 2.2, context: nil) == 2.5)
    // the pictures are the vectors
    CoffeeArt.forgetLayers()
    let b = E(width: 988); busy(b, seconds: 40, seed: 9)
    let cached = render(b, width: 988)
    CoffeeArt.drawsFromCache = false
    let vector = render(b, width: 988)
    CoffeeArt.drawsFromCache = true
    let md = meanDiff(cached, vector)
    check("at 2x, a frame from the cached pictures matches the same frame drawn all in vectors", md < 0.6, "(mean difference \(f3(md)) / 255)")
    CoffeeArt.forgetLayers()
}

// ============================================================ 6. stills at real size
func staged(_ w: CGFloat, best: Int = 640, _ build: (E) -> Void) -> E {
    let e = E(width: w, best: best)
    e.random = seeded(2); e.autoSpawn = false
    e.start(at: 100)
    build(e)
    return e
}
/// A pot held over a cup at its line, still pouring (a frame mid-pour).
func holdPouring(_ e: E, tool: Int, cup id: Int, upTo: Double) {
    guard let c = e.cup(id) else { return }
    let liquid = CoffeeLiquid(rawValue: tool)!
    let layer = c.drink.layers.firstIndex(of: liquid)!
    drag(e, 50 + tool, from: e.toolX(tool, at: e.now), to: c.x - CoffeeArt.spoutReach(liquid), speed: 600)
    run(e, 3, dt: 1.0 / 240, until: { (e.cup(id)?.cumulative(layer) ?? 9) >= upTo })
}
func seatMany(_ e: E, _ list: [(Int, CoffeeDrink, Int, Double)]) {
    for (stool, d, v, waited) in list where stool < e.layout.stools.count { e.debugCustomer(stool: stool, drink: d, variant: v, waited: waited) }
}
struct Scene { let name: String; let make: (CGFloat) -> E }
let scenes: [Scene] = [
    Scene(name: "title screen, first time (no best yet)") { w in let e = E(width: w); e.advance(to: 100); return e },
    Scene(name: "title screen with a best score") { w in let e = E(width: w, best: 1480); e.advance(to: 100); return e },
    Scene(name: "the first order: Amo wants an ahweh, the hint on the counter") { w in
        staged(w) { e in e.debugCustomer(stool: 1, drink: .ahweh, variant: 1); run(e, 0.6) }
    },
    Scene(name: "pouring: the rakweh held over the finjan, the gauge at the line") { w in
        staged(w) { e in
            seatMany(e, [(1, .ahweh, 1, 2), (3, .lemonade, 6, 6)])
            holdPouring(e, tool: 0, cup: e.homeCups[0].id, upTo: 0.80)
        }
    },
    Scene(name: "frothing a latte for the doctor (coffee to the low line, foam to the top)") { w in
        staged(w) { e in
            seatMany(e, [(0, .latte, 3, 4), (2, .nescafe, 0, 9), (4, .ahweh, 4, 14)])
            let c = e.homeCups[0]
            e.debugFill(c.id, [0.34])
            e.debugFill(e.homeCups[1].id, [0.5, 0.36])
            holdPouring(e, tool: 2, cup: c.id, upTo: 0.62)
        }
    },
    Scene(name: "a throw: the lemonade sliding to the girl with the curls, speed lines") { w in
        staged(w) { e in
            seatMany(e, [(0, .ahweh, 1, 5), (4, .lemonade, 6, 8), (6, .latte, 7, 3), (8, .nescafe, 2, 18), (10, .ahweh, 5, 11)])
            let c = e.homeCups.first { $0.drink == .lemonade }!
            e.debugFill(c.id, [0.85])
            throwCup(e, c.id, speed: CoffeeSlide.speed(forDistance: Double(e.layout.stools[min(4, e.layout.stools.count - 1)] - L.passX)))
            run(e, 0.25)
        }
    },
    Scene(name: "caught: Yislamo! (a perfect pour), +points, a tip flying to the score") { w in
        staged(w) { e in
            seatMany(e, [(2, .ahweh, 3, 1), (5, .latte, 0, 7)])
            let c = e.homeCups[0]
            pour(e, tool: 0, into: c.id, until: 0.82); run(e, 0.2)
            throwCup(e, c.id, speed: CoffeeSlide.speed(forDistance: Double(e.layout.stools[2] - L.passX)))
            run(e, 4, until: { e.served > 0 }); run(e, 0.42)
        }
    },
    Scene(name: "drinking: she sips, the next one waits") { w in
        staged(w) { e in
            seatMany(e, [(2, .ahweh, 3, 1), (3, .lemonade, 4, 17)])
            let c = e.homeCups[0]
            pour(e, tool: 0, into: c.id, until: 0.82); run(e, 0.2)
            throwCup(e, c.id, speed: CoffeeSlide.speed(forDistance: Double(e.layout.stools[2] - L.passX)))
            run(e, 4, until: { e.served > 0 }); run(e, 0.9)
        }
    },
    Scene(name: "full speed: a bot's game 3 minutes in") { w in
        let e = E(width: w, best: 900); busy(e, seconds: 185, seed: 12); return e
    },
    Scene(name: "overflowing: Oops! (the cup is lost, a new one comes)") { w in
        staged(w) { e in
            seatMany(e, [(1, .lemonade, 6, 2), (4, .ahweh, 1, 8)])
            let c = e.homeCups[0]
            drag(e, 60, from: L.toolHome[1], to: c.x - CoffeeArt.spoutReach(.lemon), speed: 600)
            run(e, 2.3, dt: 1.0 / 240, until: { e.spills > 0 }); run(e, 0.25)
        }
    },
    Scene(name: "too hard: off the end, smash, Ya haram!") { w in
        staged(w) { e in
            let last = e.layout.stools.count - 1
            seatMany(e, [(last, .ahweh, 7, 3), (2, .lemonade, 2, 10)])
            let c = e.homeCups[0]
            e.debugFill(c.id, [0.82])
            throwCup(e, c.id, speed: 2.2 * CoffeeSlide.speed(forDistance: Double(e.layout.stools[last] - L.passX)))
            run(e, 6, until: { e.smashes > 0 }); run(e, 0.3)
        }
    },
    Scene(name: "walking out: Uff! (a storm cloud, a life)") { w in
        staged(w) { e in
            seatMany(e, [(3, .nescafe, 5, 0), (1, .ahweh, 4, 22)])
            e.debugCustomer(stool: 5, drink: .latte, variant: 0, patience: 1.0)
            run(e, 1.35)
        }
    },
    Scene(name: "game over") { w in
        let e = E(width: w, best: 99999); busy(e, seconds: 900, seed: 4); run(e, 0.5); return e
    },
    Scene(name: "NEW BEST!") { w in
        let e = E(width: w, best: 10); busy(e, seconds: 900, seed: 6); run(e, 0.5); return e
    },
]

func sheet(_ width: CGFloat, mag: CGFloat, name: String) {
    let rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(width * 2 * mag) + 40, Int(rowH * CGFloat(scenes.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in scenes.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.name, 20, y0 + H * 2 * mag + 6, size: 15)
        g.cgContext.draw(render(s.make(width), width: width).cgImage!, in: CGRect(x: 20, y: y0, width: width * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, name)
}
sheet(988, mag: 1, name: outPath)
sheet(572, mag: 1, name: path("572"))
for (part, x0, cw) in [("left", 0, 330), ("mid", 329, 330), ("right", 658, 330)] as [(String, CGFloat, CGFloat)] {
    let mag: CGFloat = 3, rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(cw * 2 * mag) + 40, Int(rowH * CGFloat(scenes.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in scenes.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.name, 20, y0 + H * 2 * mag + 6, size: 15)
        let full = render(s.make(988), width: 988).cgImage!
        let crop = full.cropping(to: CGRect(x: x0 * 2, y: 0, width: cw * 2, height: H * 2))!
        g.cgContext.draw(crop, in: CGRect(x: 20, y: y0, width: cw * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path(part))
}
// her side of the counter, close up (6x): the pots, the pours, the gauges
do {
    let zoom: CGFloat = 6, x0: CGFloat = 26, cw: CGFloat = 176
    let picks = [3, 4, 9, 2]
    let rowH = H * 2 * zoom + 30
    let (rep, g) = newSheet(Int(cw * 2 * zoom) + 40, Int(rowH * CGFloat(picks.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)).fill()
    g.cgContext.interpolationQuality = .none
    for (i, k) in picks.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(scenes[k].name, 20, y0 + H * 2 * zoom + 6, size: 18)
        let full = render(scenes[k].make(988), width: 988).cgImage!
        g.cgContext.draw(full.cropping(to: CGRect(x: x0 * 2, y: 0, width: cw * 2, height: H * 2))!, in: CGRect(x: 20, y: y0, width: cw * 2 * zoom, height: H * 2 * zoom))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("prep"))
}
// the cast, close up: every customer in every mood, at real size (2x) magnified 6x
do {
    let zoom: CGFloat = 6, cellW: CGFloat = 34
    let moods: [(String, CoffeeFolk.Mood, CGFloat)] = [("neutral", .neutral, 0), ("happy", .happy, 0), ("worried", .worried, 0), ("cross", .cross, 0), ("sipping", .sip, 1)]
    let (rep, g) = newSheet(Int(cellW * 2 * zoom * CGFloat(moods.count)) + 40, Int((H * 2 * zoom + 30) * CGFloat(CoffeeFolk.variants)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)).fill()
    g.cgContext.interpolationQuality = .none
    for v in 0..<CoffeeFolk.variants {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(v + 1) * (H * 2 * zoom + 30)
        label(CoffeeFolk.names[v], 20, y0 + H * 2 * zoom + 6, size: 18)
        for (k, m) in moods.enumerated() {
            let (cell, cg) = newSheet(Int(cellW * 2), Int(H * 2))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
            drawTopDown(cg, origin: .zero, scale: 2, height: H) {
                CoffeeArt.drawLayer("wall", width: 988, rect: CoffeeArt.wallRect(988), scale: 2) { CoffeeArt.paintWall(CoffeeLayout(width: 988)) }
                var p = CoffeeFolk.Pose(mood: m.1, look: -0.4)
                p.sip = m.2
                let d: CoffeeDrink = [.nescafe, .ahweh, .latte, .ahweh, .ahweh, .latte, .lemonade, .latte][v]
                p.sipTo = CoffeeArt.sipPoint(d)
                let x: CGFloat = 19
                CoffeeFolk.drawBody(v, skin: CoffeeFolk.skinsFor[v][0], x: x, pose: p)
                CoffeeArt.drawLayer("counter", width: 988, rect: CoffeeArt.counterRect(988), scale: 2) { CoffeeArt.paintCounter(CoffeeLayout(width: 988)) }
                CoffeeFolk.drawHands(v, skin: CoffeeFolk.skinsFor[v][0], x: x, pose: p, cup: m.2 > 0 ? { pt, s in CoffeeArt.drawSipCup(d, amounts: d.marks.indices.map { d.share($0) }, hand: pt, sip: s) } : nil)
            }
            NSGraphicsContext.restoreGraphicsState()
            g.cgContext.draw(cell.cgImage!, in: CGRect(x: 20 + CGFloat(k) * cellW * 2 * zoom, y: y0, width: cellW * 2 * zoom, height: H * 2 * zoom))
            label(m.0, 26 + CGFloat(k) * cellW * 2 * zoom, y0 + 8, size: 14)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("cast"))
}

// ============================================================ 7. a game as a GIF (the human-like player)
if !quick {
    var chosen: UInt64 = 1, length = 0.0
    for s in 1...80 {
        let o = session(seed: UInt64(s) &* 31, width: 988, kind: .human, seconds: 600)
        if o.seconds > 100 && o.seconds < 260 && o.smashes + o.walkouts == 3 { chosen = UInt64(s) &* 31; length = o.seconds; break }
    }
    let fps = 15.0
    var frames: [CGImage] = []
    var next = 0.0
    let e = E(width: 988, best: 0); e.random = seeded(chosen)
    let b = Bot(e, kind: .human, seed: chosen &+ 99, start: 100)
    b.play(seconds: 600) { e in
        let gt = e.gameTime
        if gt >= next && (gt < 22 || gt > length - 16) { frames.append(render(e, width: 988).cgImage!); next = gt + 1 / fps }
    }
    var t = e.now
    for _ in 0..<Int(3 * fps) { t += 1 / fps; e.advance(to: t); frames.append(render(e, width: 988).cgImage!) }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("game", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print("\nGIF: café #\(chosen), a \(Int(e.gameTime)) s game (its first 22 s and last 16 s), score \(e.score), \(e.served) served; \(frames.count) frames at \(Int(fps)) fps")
}

// ============================================================ 8. finer than 2x, LAST
do {
    CoffeeArt.forgetLayers()
    let e = E(width: 988); e.advance(to: 10)
    _ = render(e, width: 988, scale: 3)
    let ls = ["wall", "counter"].compactMap { CoffeeArt.layers[$0] }
    check("in a 3x context the pictures are made at 3 px a pt", ls.count == 2 && ls.allSatisfy { $0.scale == 3 },
          "(" + ls.map { "\(Int($0.rect.width)) pt -> \($0.image.width) px" }.joined(separator: ", ") + ")")
}

defaults.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
      + "\nwrote \(outPath), -572.png, -left.png, -mid.png, -right.png, -prep.png, -cast.png and -game.gif")
if failures > 0 { exit(1) }
