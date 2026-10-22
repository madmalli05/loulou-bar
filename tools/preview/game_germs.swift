import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// Germ Smash, proved offscreen: the layout at every width, the rules on a virtual clock (spawning, a hit or a miss by
// x, lives, the good bacterium, the sanitizer, the combo, the ramp, game over, the best score), the view's clock (no
// frame timer on the title screen, none while paused), the log and the haptics, players with a ~200 ms reaction, both
// hosts, a frame's cost, stills of every state at 988 and 572 pt, close-ups, and a GIF of a simulated game.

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

/// A seeded random source, so every run plays the same game.
func seeded(_ seed: UInt64) -> () -> Double {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
}
struct Rng {
    var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(1e-9, next()), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) }
}

typealias E = GermSmashEngine

/// A game on a virtual clock, nothing coming up by itself (the test places every critter).
func quiet(width: CGFloat = 988, best: Int = 0, at t: Double = 100) -> E {
    let e = E(width: width, best: best)
    e.random = seeded(1)
    e.autoSpawn = false
    e.tap(x: 500, at: t)
    return e
}
func live(_ e: E, _ id: Int) -> E.Critter? { e.critters.first { $0.id == id } }
extension GermSmashEngine {
    /// debugPlace, insisting the dish is free (a scene that puts two critters in one dish is a bug in the scene).
    @discardableResult
    func put(_ kind: Kind, dish: Int, variant: Int = 0) -> Int {
        guard let id = debugPlace(kind, dish: dish, variant: variant) else { fatalError("scene bug: dish \(dish) is taken") }
        return id
    }
}

// ============================================================ 1. layout
print("layout (dishes evenly spaced from the width; every dish owns its whole column for taps):")
do {
    for (w, n) in [(572, 7), (700, 7), (800, 7), (900, 8), (988, 9), (1000, 9)] as [(CGFloat, Int)] {
        let L = GermSmashLayout(width: w)
        // every x from the back button's edge to the bar's end lands on a dish, and on the right one
        var ok = true, worst: CGFloat = 0
        var x: CGFloat = 0
        while x < w {
            let d = L.dish(at: x)
            if x < GermSmashLayout.backWidth { if d != nil { ok = false } }
            else if let d {
                let nearest = (0..<L.count).min { abs(L.center($0) - x) < abs(L.center($1) - x) }!
                if d != nearest && x >= L.playLeft && x < L.playRight && abs(abs(L.center(d) - x) - abs(L.center(nearest) - x)) > 1 { ok = false }
                worst = max(worst, abs(L.center(d) - x))
            } else { ok = false }
            x += 0.25
        }
        // each dish's picture sits inside its own column, clear of the back button and the score
        let dishesInside = (0..<L.count).allSatisfy { i in
            let c = L.center(i), lo = L.playLeft + L.column * CGFloat(i), hi = lo + L.column
            return c - L.dishHalfWidth > lo + 2 && c + L.dishHalfWidth < hi - 2
        }
        check("at \(Int(w)) pt: \(L.count) dishes, every tap on the nearest dish, the back button on none", L.count == n && ok && dishesInside,
              String(format: "(columns %.0f pt, dishes %.0f pt wide)", L.column, 2 * L.dishHalfWidth))
    }
    let L = GermSmashLayout(width: 572)
    check("the narrowest bar still gives every dish a finger-sized column (>= 60 pt)", L.column >= 60, String(format: "(%.0f pt)", L.column))
}

// ============================================================ 2. the rules on a virtual clock
print("\nthe rules (virtual clock):")
do {
    // spawning: the first germ comes 0.9 s after the start; never two in a dish; never more than the cap
    let e = E(width: 988)
    e.random = seeded(7)
    e.tap(x: 500, at: 100)
    check("the first tap on the title screen starts a game", e.phase == .playing && e.lives == 3 && e.score == 0)
    e.advance(to: 100.89)
    let none = e.critters.isEmpty
    e.advance(to: 100.91)
    check("the first germ comes up 0.9 s after the start", none && e.critters.count == 1, "(\(e.critters.count) up)")
    var doubled = false, overCap = false, usedDishes = Set<Int>(), maxLiveSeen = 0, kinds = [E.Kind: Int]()
    var seenIDs = Set<Int>()
    var t = 100.91
    // a perfect, instant player, so the game runs for minutes
    while t < 400 && e.phase == .playing {
        t += 1.0 / 60
        e.advance(to: t)
        let up = e.critters.filter { $0.fate == .live }
        if Set(up.map { $0.dish }).count != up.count { doubled = true }
        if up.count > E.maxLive(at: e.gameTime) { overCap = true }
        maxLiveSeen = max(maxLiveSeen, up.count)
        for c in up where !seenIDs.contains(c.id) { seenIDs.insert(c.id); usedDishes.insert(c.dish); kinds[c.kind, default: 0] += 1 }
        for c in up where c.kind != .good && t - c.born > 0.25 { e.tap(x: e.layout.center(c.dish), at: t) }
    }
    check("never two critters in one dish", !doubled)
    check("never more up at once than the ramp allows (1, then 2 ... 5)", !overCap, "(at most \(maxLiveSeen) seen)")
    check("they come up all along the bar", usedDishes.count == 9, "(\(usedDishes.count) of 9 dishes)")
    check("germs, good guys and sanitizers all turn up", (kinds[.germ] ?? 0) > 100 && (kinds[.good] ?? 0) > 5 && (kinds[.sanitizer] ?? 0) > 3,
          "(\(kinds[.germ] ?? 0) germs, \(kinds[.good] ?? 0) good, \(kinds[.sanitizer] ?? 0) sanitizers in 300 s)")
    check("an instant player who never smashes a good guy is never beaten in 300 s", e.phase == .playing && e.lives == 3,
          "(lives \(e.lives), score \(e.score))")
}
do {
    // hit or miss by x: the whole column counts
    let e = quiet()
    let L = e.layout
    let lo = L.playLeft + L.column * 3, hi = lo + L.column
    var hits = 0
    for x in [lo + 0.5, L.center(3), hi - 0.5] {
        e.put(.germ, dish: 3)
        e.advance(to: e.now + 0.3)
        if e.tap(x: x, at: e.now) == .smashed { hits += 1 }
        e.advance(to: e.now + 0.6)
    }
    check("a tap anywhere in the dish's column smashes it (left edge, middle, right edge)", hits == 3)
    e.put(.germ, dish: 3)
    e.advance(to: e.now + 0.3)
    let r1 = e.tap(x: lo - 1, at: e.now), r2 = e.tap(x: hi + 1, at: e.now)
    check("a tap in the next column is a miss (the germ stays up)", r1 == .whiff && r2 == .whiff && e.critters.contains { $0.dish == 3 && $0.fate == .live })
    let back = e.tap(x: 10, at: e.now)
    check("the back button's x is no dish's", back == .ignored)
    // the last column reaches out under the score, the first back to the back button
    e.put(.germ, dish: 8); e.put(.germ, dish: 0)
    e.advance(to: e.now + 0.3)
    check("taps under the score count for the last dish, and right beside the back button for the first",
          e.tap(x: 980, at: e.now) == .smashed && e.tap(x: 29, at: e.now) == .smashed)
}
do {
    // late taps: the bar sends a tap on release, so a germ that has just hidden still counts for 0.22 s
    let e = quiet()
    let id = e.put(.germ, dish: 2)
    let c = live(e, id)!
    e.advance(to: c.hidden + 0.15)
    let late = e.tap(x: e.layout.center(2), at: e.now)
    check("a tap 0.15 s after the germ hid still smashes it (the release comes after the touch)", late == .smashed && e.lives == 3)
    let id2 = e.put(.germ, dish: 4)
    let c2 = live(e, id2)!
    e.advance(to: c2.deadline + 0.01)
    let after = e.tap(x: e.layout.center(4), at: e.now)
    check("after that it has escaped: one life lost, and the tap is a miss", after == .whiff && e.lives == 2 && live(e, id2)?.fate != .live)
    // a germ is hittable from the moment it starts to rise to its deadline: rise + stay + duck + grace
    let shortest = E.rise + E.stay(at: 1e6) * 0.9 + E.duck + E.grace
    check("even at full speed a germ can be hit for at least 1.1 s", shortest >= 1.1, String(format: "(%.2f s)", shortest))
}
do {
    // lives: three escapes and it is over
    let e = quiet()
    var events: [E.Event] = []
    e.onEvent = { events.append($0) }
    for d in [1, 3, 5] {
        let id = e.put(.germ, dish: d)
        e.advance(to: live(e, id)!.deadline + 0.05)
    }
    check("each escaped germ costs a life; the third ends the game", e.phase == .over && e.lives == 0
          && events.filter { $0 == .escaped }.count == 3 && events.contains(.gameOver(score: 0, newBest: false)))
    check("each lost heart is marked for its little break animation", e.heartLostAt.allSatisfy { $0.isFinite })
    check("taps on the game-over screen are ignored for 0.8 s", e.tap(x: 500, at: e.now + 0.5) == .ignored && e.phase == .over)
    let again = e.tap(x: 500, at: e.overAt + 0.85)
    check("...then a tap plays again (3 lives, score 0)", again == .started && e.phase == .playing && e.lives == 3 && e.score == 0)
}
do {
    // the good bacterium
    let e = quiet()
    var events: [E.Event] = []
    e.onEvent = { events.append($0) }
    let g = e.put(.good, dish: 4)
    e.advance(to: e.now + 0.4)
    let r = e.tap(x: e.layout.center(4), at: e.now)
    check("smashing the good bacterium costs a life and says so", r == .goodHit && e.lives == 2 && e.score == 0
          && e.message?.text == "Don't smash the good guys!" && events.contains(.goodHit) && live(e, g)?.fate == .hurt)
    let e2 = quiet()
    let g2 = e2.put(.good, dish: 6)
    e2.advance(to: live(e2, g2)!.deadline + 1)
    check("left alone, it ducks away and nothing is lost", e2.lives == 3 && e2.critters.first { $0.id == g2 }.map { $0.fate == .spared } ?? true)
    // the spawner keeps clear of the message's dishes
    let e3 = E(width: 988); e3.random = seeded(3); e3.tap(x: 500, at: 100)
    var clash = 0, messages = 0
    var t = 100.0
    while t < 260 && e3.phase == .playing {
        t += 1.0 / 30
        e3.advance(to: t)
        for c in e3.critters where c.fate == .live && t - c.born > 0.3 {
            if c.kind == .good { if messages < 2 { e3.tap(x: e3.layout.center(c.dish), at: t); messages += 1 } }
            else { e3.tap(x: e3.layout.center(c.dish), at: t) }
        }
        if let m = e3.message {
            let under = e3.layout.dishes(under: e3.layout.messageSpan(for: m.dish))
            for c in e3.critters where c.fate == .live && c.born > m.at && under.contains(c.dish) { clash += 1 }
        }
    }
    check("no critter is born under the message while it shows", clash == 0 && messages == 2, "(\(messages) messages, \(clash) clashes)")
}
do {
    // the sanitizer
    let e = quiet()
    var events: [E.Event] = []
    e.onEvent = { events.append($0) }
    let ids = [0, 2, 7, 8].map { e.put(.germ, dish: $0) }
    let good = e.put(.good, dish: 5)
    e.advance(to: e.now + 0.3)
    let bottle = e.put(.sanitizer, dish: 4)
    e.advance(to: e.now + 0.3)
    let before = e.score
    let r = e.tap(x: e.layout.center(4), at: e.now)
    let wiped = ids.compactMap { live(e, $0) }.filter { $0.fate == .wiped }
    check("tapping the sanitizer wipes every germ on the bar", r == .sanitized && wiped.count == 4 && events.contains(.sanitized(wiped: 4, points: 40)),
          "(\(wiped.count) wiped, +\(e.score - before))")
    check("...but not the good bacterium", live(e, good)?.fate == .live)
    let arrivals = wiped.map { ($0.dish, $0.wipedAt - e.now) }.sorted { $0.1 < $1.1 }
    check("the whoosh reaches the nearest first (the farthest within a second)", arrivals.map { $0.0 } == [2, 7, 8, 0] || arrivals.map { $0.0 } == [2, 7, 0, 8],
          "(" + arrivals.map { String(format: "dish %d at +%.2f s", $0.0, $0.1) }.joined(separator: ", ") + ")")
    e.advance(to: e.now + 3)
    check("no life lost to the wiped germs, and the bottle is used up", e.lives == 3 && live(e, bottle) == nil)
}
do {
    // the combo
    let e = quiet()
    var got: [Int] = []
    func smashAt(_ d: Int, after dt: Double) {
        e.advance(to: e.now + dt)
        e.put(.germ, dish: d)
        e.advance(to: e.now + 0.05)
        let s = e.score
        e.tap(x: e.layout.center(d), at: e.now)
        got.append(e.score - s)
    }
    smashAt(1, after: 0); smashAt(3, after: 0.4); smashAt(5, after: 0.5); smashAt(7, after: 0.6)
    check("quick consecutive smashes: +10, +20, +30, +40", got == [10, 20, 30, 40], "\(got)")
    smashAt(2, after: 1.2)
    check("a pause (over 0.7 s) starts the count again", got.last == 10)
    smashAt(4, after: 0.3)
    e.tap(x: e.layout.center(8), at: e.now + 0.1)            // an empty dish
    smashAt(6, after: 0.2)
    check("a miss (an empty dish) breaks the combo", got.suffix(2) == [20, 10], "\(Array(got.suffix(2)))")
    for d in [0, 1, 2, 3, 4, 5, 6] { smashAt(d, after: 0.2) }
    check("the multiplier tops out at x5", got.suffix(3) == [50, 50, 50] && e.multiplier == 5, "\(Array(got.suffix(3)))")
}
do {
    // the difficulty ramp
    let stays = stride(from: 0.0, through: 240, by: 10).map { E.stay(at: $0) }
    let gaps = stride(from: 0.0, through: 240, by: 10).map { E.interval(at: $0) }
    let caps = stride(from: 0.0, through: 240, by: 1).map { E.maxLive(at: $0) }
    check("germs stay up for less and less time (1.6 s -> 0.72 s)", zip(stays, stays.dropFirst()).allSatisfy { $0 > $1 } && stays.first! > 1.55 && stays.last! < 0.8,
          String(format: "(%.2f s at 0, %.2f at 60 s, %.2f at 120 s)", E.stay(at: 0), E.stay(at: 60), E.stay(at: 120)))
    check("they come faster and faster (1.2 s apart -> 0.4 s)", zip(gaps, gaps.dropFirst()).allSatisfy { $0 > $1 },
          String(format: "(%.2f s at 0, %.2f at 60 s, %.2f at 120 s)", E.interval(at: 0), E.interval(at: 60), E.interval(at: 120)))
    check("and more at once later (1 -> 5)", zip(caps, caps.dropFirst()).allSatisfy { $0 <= $1 } && caps.first == 1 && caps.last == 5)
    // measured: how many come up in a 10 s window, early, mid and late (an instant player keeps the game going)
    let e = E(width: 988); e.random = seeded(11); e.tap(x: 500, at: 100)
    var born: [Double] = []
    var seen = Set<Int>()
    var t = 100.0
    while t < 260 && e.phase == .playing {
        t += 1.0 / 60
        e.advance(to: t)
        for c in e.critters where c.fate == .live {
            if !seen.contains(c.id) { seen.insert(c.id); born.append(c.born - 100) }
            if c.kind != .good && t - c.born > 0.2 { e.tap(x: e.layout.center(c.dish), at: t) }
        }
    }
    func rate(_ a: Double) -> Int { born.filter { $0 >= a && $0 < a + 10 }.count }
    check("measured: more and more per 10 s", rate(0) < rate(50) && rate(50) < rate(120),
          "(\(rate(0)) in the first 10 s, \(rate(50)) at 50-60 s, \(rate(120)) at 120-130 s)")
}
do {
    // best score
    var saved: [Int] = []
    let e = quiet(best: 50)
    e.onBest = { saved.append($0) }
    for d in 0..<9 { e.put(.germ, dish: d); e.advance(to: e.now + 0.1); e.tap(x: e.layout.center(d), at: e.now); e.advance(to: e.now + 1.2) }
    for d in [0, 4, 8] { let id = e.put(.germ, dish: d); e.advance(to: live(e, id)!.deadline + 0.01) }
    check("beating the best: NEW BEST, saved once", e.phase == .over && e.newBest && e.score == 90 && e.best == 90 && saved == [90],
          "(score \(e.score), best \(e.best), saved \(saved))")
    let e2 = quiet(best: 500)
    e2.onBest = { saved.append($0) }
    for d in [0, 4, 8] { let id = e2.put(.germ, dish: d); e2.advance(to: live(e2, id)!.deadline + 0.01) }
    check("a worse game does not touch it", !e2.newBest && e2.best == 500 && saved.count == 1)
    let e3 = quiet(best: 0)
    var s3: [Int] = []
    e3.onBest = { s3.append($0) }
    e3.put(.germ, dish: 3); e3.advance(to: e3.now + 0.2); e3.tap(x: e3.layout.center(3), at: e3.now)
    e3.abandon()
    check("leaving mid-game keeps a best she earned (and goes back to the title)", e3.phase == .title && s3 == [10] && e3.best == 10)
}
do {
    // the same game whatever the frame rate (everything happens at its own moment)
    func run(dt: Double) -> (Double, [String], Int) {
        let e = E(width: 988); e.random = seeded(5); e.tap(x: 500, at: 100)
        var t = 100.0
        var events: [String] = []
        var ids = Set<Int>()
        e.onEvent = { ev in events.append(String(format: "%.9f ", e.now) + "\(ev)") }
        while e.phase == .playing && t < 400 {
            t += dt; e.advance(to: t)
            for c in e.critters { ids.insert(c.id) }
        }
        return (e.overAt, events, ids.count)
    }
    let a = run(dt: 1.0 / 60), b = run(dt: 0.37), c = run(dt: 2.5)
    check("the same game at 60 fps, at ~3 fps and in 2.5 s jumps", a.0 == b.0 && b.0 == c.0 && a.1 == b.1 && b.1 == c.1,
          String(format: "(%d events at the same moments; over at +%.3f s every time)", a.1.count, a.0 - 100))
}

// ============================================================ 3. the view: its clock, taps, log, haptics, best score
print("\nthe view:")
let suite = "ca.loulou.germs.preview"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
final class Rig {
    var clock: CFTimeInterval = 1000
    let view: GermSmashView
    var logs: [String] = []
    var haptics: [Bool] = []
    var touches = 0
    var exits = 0
    init(width: CGFloat = 988, seed: UInt64 = 21) {
        view = GermSmashView(frame: NSRect(x: 0, y: 0, width: width, height: 30), defaults: defaults)
        view.log = { [unowned self] in self.logs.append($0) }
        view.now = { [unowned self] in self.clock }
        view.engine.random = seeded(seed)
        view.onHaptic = { [unowned self] in self.haptics.append($0) }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onExit = { [unowned self] in self.exits += 1 }
    }
    func run(_ seconds: Double, fps: Double = 30, until stop: ((GermSmashView) -> Bool)? = nil, each: ((GermSmashView) -> Void)? = nil) {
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
    check("a new view is paused: no timer", v.paused && v.frameInterval == nil)
    v.paused = false
    check("on the title screen: no frame timer at all", v.engine.phase == .title && v.frameInterval == nil)
    v.handleTap(at: 400)
    check("the first tap starts a game: 30 fps", v.engine.phase == .playing && v.frameInterval.map { abs($0 - 1.0 / 30) < 1e-9 } == true)
    // play: smash the germs (never the good guys) for 15 s
    var smashedLight = 0
    r.run(15) { v in
        for c in v.engine.critters where c.fate == .live && r.clock - c.born > 0.3 && c.kind == .germ {
            let before = r.haptics.count
            v.handleTap(at: v.engine.layout.center(c.dish))
            if r.haptics.count == before + 1 && r.haptics.last == false { smashedLight += 1 }
        }
    }
    check("a smash is a light haptic", smashedLight > 5 && v.engine.phase == .playing, "(\(smashedLight) light taps)")
    check("still 30 fps while a game is on", v.frameInterval.map { abs($0 - 1.0 / 30) < 1e-9 } == true)
    // now stop playing: the germs escape and the game ends
    r.run(30, until: { $0.engine.phase == .over })
    check("a lost life is a firm haptic", r.haptics.filter { $0 }.count == 3, "(\(r.haptics.filter { $0 }.count) firm)")
    check("the game ended", v.engine.phase == .over)
    let overInterval = v.frameInterval
    r.run(2.5)
    check("game over: 30 fps for the burst, then a 2 Hz blink", overInterval.map { abs($0 - 1.0 / 30) < 1e-9 } == true && v.frameInterval == 0.5,
          "(\(String(describing: overInterval)) then \(String(describing: v.frameInterval)))")
    check("the log: the start and the end of the game, nothing per frame", r.logs.count == 2 && r.logs[0].hasPrefix("germs: start at 988 pt, 9 dishes")
          && r.logs[1].hasPrefix("germs: game over at"), "\(r.logs)")
    let best = defaults.integer(forKey: GermSmashView.bestKey)
    check("the best score is saved under game.germs.best", best == v.engine.score && best > 0, "(\(best))")
    v.paused = true
    check("paused: no timer at all", v.frameInterval == nil && v.engine.phase == .title)
    let drawnBefore = v.framesDrawn
    r.run(5)
    check("paused: ticks change nothing", v.frameInterval == nil && v.framesDrawn == drawnBefore)
    v.paused = false
    check("back on screen: the title, still no timer", v.engine.phase == .title && v.frameInterval == nil)
    // the back button works in every phase and never starts a game
    let exitsBefore = r.exits
    v.handleTap(at: 12)
    check("a tap on the back button calls onExit (and does not start a game)", r.exits == exitsBefore + 1 && v.engine.phase == .title)
    v.handleTap(at: 400)
    r.run(1)
    v.handleTap(at: 27.5)
    check("...also mid-game", r.exits == exitsBefore + 2 && r.logs.last?.hasPrefix("germs: back mid-game") == true)
    v.paused = true
    check("leaving mid-game: paused, no timer, back to the title", v.frameInterval == nil && v.engine.phase == .title)
    check("every tap told the app (its idle clock)", r.touches >= 10, "(\(r.touches) taps)")
    // a later view starts with the saved best
    let r2 = Rig()
    check("a new view reads the saved best", r2.view.engine.best == best)
    // the view follows its width: the title re-counts the dishes, a game keeps its own
    r2.view.setFrameSize(NSSize(width: 572, height: 30))
    check("laid out at 572 pt: 7 dishes", r2.view.engine.dishCount == 7)
    r2.view.paused = false
    r2.view.handleTap(at: 300)
    r2.view.setFrameSize(NSSize(width: 988, height: 30))
    check("widened mid-game: the same 7 dishes, re-spaced", r2.view.engine.dishCount == 7 && r2.view.engine.layout.column > 120)
}

// ============================================================ 4. players with a ~200 ms reaction
print("\nplayers (reaction ~200 ms, the tap lands on release ~90 ms later, the finger travels between dishes):")
struct Player {
    var reaction = 0.20, reactionSD = 0.05
    var release = 0.09
    var travelPerPt = 0.00035, travelBase = 0.06
    var jitter: CGFloat = 8
    var lapse = 0.03            // a germ she never notices
    var goodMistake = 0.05      // a good guy smashed by reflex
}
struct GameResult { var seconds: Double; var score: Int; var smashed: Int; var goodHits: Int; var sanitizers: Int; var maxMult: Int; var escapes: Int }

/// Plays one game; `frame` sees every 1/60 s.
func play(seed: UInt64, player p: Player, width: CGFloat = 988, maxSeconds: Double = 600, fps: Double = 60,
          frame: ((E, Double) -> Void)? = nil) -> GameResult {
    let e = E(width: width)
    e.random = seeded(seed)
    var rng = Rng(s: seed &* 7919 &+ 17)
    var res = GameResult(seconds: 0, score: 0, smashed: 0, goodHits: 0, sanitizers: 0, maxMult: 1, escapes: 0)
    e.onEvent = { ev in
        switch ev {
        case .goodHit: res.goodHits += 1
        case .sanitized: res.sanitizers += 1
        case .escaped: res.escapes += 1
        case .smashed(_, let m): res.maxMult = max(res.maxMult, m)
        default: break
        }
    }
    var t = 50.0
    e.tap(x: 400, at: t)
    var seen = Set<Int>()
    var planned: [(t: Double, x: CGFloat, id: Int)] = []
    var free = t                 // when the finger is free again
    var fingerX: CGFloat = width / 2
    while e.phase == .playing && e.gameTime < maxSeconds {
        let next = t + 1 / fps
        for c in e.critters where c.fate == .live && !seen.contains(c.id) {
            seen.insert(c.id)
            let go: Bool
            switch c.kind {
            case .germ: go = rng.next() >= p.lapse
            case .good: go = rng.next() < p.goodMistake
            case .sanitizer: go = true
            }
            guard go else { continue }
            let x = e.layout.center(c.dish) + CGFloat(rng.gauss()) * p.jitter * 0.5
            let land = max(c.born + max(0.08, p.reaction + rng.gauss() * p.reactionSD), free + p.travelBase + p.travelPerPt * Double(abs(x - fingerX)))
            let at = land + p.release
            planned.append((at, x, c.id))
            free = at
            fingerX = x
        }
        planned.sort { $0.t < $1.t }
        while let f = planned.first, f.t <= next {
            planned.removeFirst()
            // she does not tap a germ she has seen wiped or go back for one that is gone
            if let c = e.critters.first(where: { $0.id == f.id }), c.fate == .live { e.tap(x: f.x, at: f.t) }
            if e.phase != .playing { break }
        }
        e.advance(to: next)
        t = next
        frame?(e, t)
    }
    res.seconds = e.gameTime; res.score = e.score; res.smashed = e.smashCount
    return res
}
do {
    let human = Player()
    var results: [GameResult] = []
    for s in 1...240 { results.append(play(seed: UInt64(s), player: human)) }
    let lengths = results.map { $0.seconds }.sorted(), scores = results.map { $0.score }.sorted()
    func alive(_ s: Double) -> Double { Double(lengths.filter { $0 >= s }.count) / Double(lengths.count) * 100 }
    print(String(format: "  a human-like player (3%% of germs unnoticed, 5%% of good guys smashed by reflex), 240 games:"))
    print(String(format: "    still playing after 20 s: %.0f%%   45 s: %.0f%%   90 s: %.0f%%   180 s: %.0f%%", alive(20), alive(45), alive(90), alive(180)))
    print(String(format: "    median game %.0f s, median score %d; best 10%% score %d+; worst 10%% over by %.0f s",
                 lengths[lengths.count / 2], scores[scores.count / 2], scores[scores.count * 9 / 10], lengths[lengths.count / 10]))
    let withSan = results.filter { $0.seconds > 45 }
    print(String(format: "    sanitizers used per game over 45 s: %.1f; a x3 combo reached in %.0f%% of games, x5 in %.0f%%",
                 Double(withSan.map { $0.sanitizers }.reduce(0, +)) / Double(max(1, withSan.count)),
                 Double(results.filter { $0.maxMult >= 3 }.count) / Double(results.count) * 100,
                 Double(results.filter { $0.maxMult >= 5 }.count) / Double(results.count) * 100))
    check("the start is gentle: at least 85% are still playing after 20 s", alive(20) >= 85, String(format: "(%.0f%%)", alive(20)))
    check("it gets hard: fewer than 20% last three minutes", alive(180) < 20, String(format: "(%.0f%%)", alive(180)))
    check("the median game lasts 45-150 s", lengths[lengths.count / 2] >= 45 && lengths[lengths.count / 2] <= 150, String(format: "(%.0f s)", lengths[lengths.count / 2]))

    var careful = Player(); careful.lapse = 0; careful.goodMistake = 0
    var cr: [GameResult] = []
    for s in 1...60 { cr.append(play(seed: UInt64(500 + s), player: careful, maxSeconds: 300)) }
    let cl = cr.map { $0.seconds }.sorted()
    print(String(format: "  a careful player (never misses one she saw, never smashes a good guy), 60 games of up to 300 s: median %.0f s, %.0f%% reach 300 s",
                 cl[cl.count / 2], Double(cl.filter { $0 >= 299 }.count) / Double(cl.count) * 100))
    check("fair: a careful player with a 200 ms reaction lasts at least 2 minutes in nearly every game", Double(cl.filter { $0 >= 120 }.count) / Double(cl.count) >= 0.9,
          "(\(cl.filter { $0 >= 120 }.count) of \(cl.count))")
}

// ============================================================ 5. both hosts, the top edge, a frame's cost
print("\nhosts and cost:")
func viewPixels(_ v: GermSmashView, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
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
func render(_ e: E, width W: CGFloat, scale s: CGFloat = 2) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(W * s), Int(H * s))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: s, height: H) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        GermSmashArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// Draws a given engine the way GermSmashView.draw does (flipping a bottom-up host itself).
final class GermSmashProbe: NSView {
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
        GermSmashArt.draw(engine, in: bounds)
    }
}
func probeWidePixels(_ v: NSView, flipped: Bool, scale: CGFloat = 2) -> NSBitmapImageRep {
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

// ---- the stills' scenes, scripted on a virtual clock (nothing comes up by itself)
struct Scene { let name: String; let make: (CGFloat) -> E }
func smashQuick(_ e: E, _ d: Int, gap: Double = 0.3) {
    e.put(.germ, dish: d, variant: d % 2)
    e.advance(to: e.now + gap)
    e.tap(x: e.layout.center(d), at: e.now)
}
func dish(_ e: E, _ f: CGFloat) -> Int { min(e.dishCount - 1, Int(f * CGFloat(e.dishCount))) }
let scenes: [Scene] = [
    Scene(name: "title screen, first time (no best yet)") { w in let e = E(width: w); return e },
    Scene(name: "title screen with a best score") { w in let e = E(width: w, best: 420); return e },
    Scene(name: "mid-game: germs up, one rising, a good guy (leave it!), a x3 combo going") { w in
        let e = quiet(width: w, best: 600)
        let n = e.dishCount
        // roles by dish: green up, good guy, purple up, green up; three quick smashes; one just rising
        let (green1, good, purple, green2) = (1, n / 2, n - 3, n - 1)
        let smashes = [0, 2, n - 2], rising: Int? = n >= 9 ? 3 : nil        // at 7 dishes every one is taken
        for d in [0, 2, 4, 6, 1, 3] { smashQuick(e, d, gap: 0.12) }
        e.advance(to: e.now + 1.3)
        let lost = e.put(.germ, dish: 5); e.advance(to: live(e, lost)!.deadline + 1.2)
        e.put(.germ, dish: green1, variant: 0); e.advance(to: e.now + 0.25)
        e.put(.good, dish: good); e.advance(to: e.now + 0.2)
        e.put(.germ, dish: purple, variant: 1); e.advance(to: e.now + 0.15)
        e.put(.germ, dish: green2, variant: 0); e.advance(to: e.now + 0.3)
        for d in smashes { smashQuick(e, d, gap: 0.05) }
        if let r = rising { e.put(.germ, dish: r, variant: 0) }
        e.advance(to: e.now + 0.06)
        return e
    },
    Scene(name: "a smash: the squish, the splat, +10 (and +20 x2 from the one before)") { w in
        let e = quiet(width: w)
        e.put(.germ, dish: 2, variant: 1); e.put(.germ, dish: 3, variant: 0); e.put(.germ, dish: dish(e, 0.8), variant: 0)
        e.advance(to: e.now + 0.6)
        e.tap(x: e.layout.center(2), at: e.now)
        e.advance(to: e.now + 0.25)
        e.tap(x: e.layout.center(3), at: e.now)
        e.advance(to: e.now + 0.05)
        return e
    },
    Scene(name: "the good bacterium smashed: Don't smash the good guys! (a heart breaks)") { w in
        let e = quiet(width: w)
        e.put(.germ, dish: 0, variant: 1); e.put(.germ, dish: e.dishCount - 1, variant: 0)
        let g = e.put(.good, dish: 3)
        e.advance(to: e.now + 0.5)
        e.tap(x: e.layout.center(live(e, g)!.dish), at: e.now)
        e.advance(to: e.now + 0.2)
        return e
    },
    Scene(name: "the sanitizer, tapped: the whoosh rolls out both ways, germs dissolve as it reaches them") { w in
        let e = quiet(width: w)
        let n = e.dishCount, b = n / 2 - 1
        for d in [0, 1, n - 2, n - 1] { e.put(.germ, dish: d, variant: d % 2) }
        e.put(.good, dish: n / 2 + 1)
        e.advance(to: e.now + 0.35)
        e.put(.sanitizer, dish: b)
        e.advance(to: e.now + 0.4)
        e.tap(x: e.layout.center(b), at: e.now)
        e.advance(to: e.now + 0.2)
        return e
    },
    Scene(name: "...0.25 s later") { w in
        let e = quiet(width: w)
        let n = e.dishCount, b = n / 2 - 1
        for d in [0, 1, n - 2, n - 1] { e.put(.germ, dish: d, variant: d % 2) }
        e.put(.good, dish: n / 2 + 1)
        e.advance(to: e.now + 0.35)
        e.put(.sanitizer, dish: b)
        e.advance(to: e.now + 0.4)
        e.tap(x: e.layout.center(b), at: e.now)
        e.advance(to: e.now + 0.45)
        return e
    },
    Scene(name: "a sanitizer comes up (glowing, twinkling) among the germs") { w in
        let e = quiet(width: w)
        e.put(.germ, dish: 1, variant: 0); e.put(.germ, dish: dish(e, 0.8), variant: 1)
        e.advance(to: e.now + 0.3)
        e.put(.sanitizer, dish: dish(e, 0.5))
        e.advance(to: e.now + 0.55)
        return e
    },
    Scene(name: "a germ escaped: a broken heart rises from its dish, a heart is lost") { w in
        let e = quiet(width: w)
        let id = e.put(.germ, dish: 4, variant: 1)
        e.put(.germ, dish: dish(e, 0.85), variant: 0)
        e.advance(to: live(e, id)!.deadline + 0.28)
        return e
    },
    Scene(name: "game over (no new best)") { w in
        let e = quiet(width: w, best: 420)
        for d in [0, 2, 4, 6, 1, 3, 5] { smashQuick(e, d, gap: 0.5); e.advance(to: e.now + 1.1) }
        for d in [2, 5, 6] { let id = e.put(.germ, dish: d); e.advance(to: live(e, id)!.deadline + 0.02) }
        e.advance(to: e.now + 1.6)
        return e
    },
    Scene(name: "NEW BEST! (the mug jumps for joy, confetti, sparkles)") { w in
        let e = quiet(width: w, best: 60)
        for d in [0, 2, 4, 6, 1, 3, 5] { smashQuick(e, d, gap: 0.2) }
        for d in [2, 5, 6] { let id = e.put(.germ, dish: d); e.advance(to: live(e, id)!.deadline + 0.02) }
        e.advance(to: e.now + 0.55)
        return e
    },
    Scene(name: "NEW BEST!, settled: tap to play again") { w in
        let e = quiet(width: w, best: 60)
        for d in [0, 2, 4, 6, 1, 3, 5] { smashQuick(e, d, gap: 0.2) }
        for d in [2, 5, 6] { let id = e.put(.germ, dish: d); e.advance(to: live(e, id)!.deadline + 0.02) }
        e.advance(to: e.now + 2.4)
        return e
    },
]

do {
    // both hosts: the same picture through a bottom-up and a top-down host, in every scene, at both widths
    var worst = 0.0, apart = 999.0
    for w in [988, 572] as [CGFloat] {
        for s in scenes {
            let src = s.make(w)
            // the scene's engine, drawn the way GermSmashView.draw does it
            let probe = GermSmashProbe(frame: NSRect(x: 0, y: 0, width: w, height: H), engine: src)
            let a = probeWidePixels(probe, flipped: false), b = probeWidePixels(probe, flipped: true)
            worst = max(worst, meanDiff(a, b))
            let (fl, fg) = newSheet(a.pixelsWide, a.pixelsHigh)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
            fg.cgContext.translateBy(x: 0, y: CGFloat(a.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
            fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: a.pixelsWide, height: a.pixelsHigh))
            NSGraphicsContext.restoreGraphicsState()
            apart = min(apart, meanDiff(b, fl))
        }
    }
    check("every scene: the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
    // and the real view (its own draw) through both hosts, mid-game
    let r = Rig(seed: 4); r.view.paused = false; r.view.handleTap(at: 500)
    r.run(14) { v in for c in v.engine.critters where c.fate == .live && r.clock - c.born > 0.6 && c.kind == .germ { v.handleTap(at: v.engine.layout.center(c.dish)) } }
    let d = meanDiff(viewPixels(r.view, flipped: false), viewPixels(r.view, flipped: true))
    check("the view itself, mid-game: identical on both hosts", d < 0.5, String(format: "(%.4f / 255)", d))
}

do {
    // the top edge: every critter at the top of its pop (the overshoot), unclipped, on a transparent sheet with headroom
    var top = CGFloat.infinity, worst = ""
    let sc: CGFloat = 2, pad: CGFloat = 20
    for (kind, variant, name) in [(E.Kind.germ, 0, "green germ"), (.germ, 1, "purple germ"), (.good, 0, "good bacterium"), (.sanitizer, 0, "sanitizer")] {
        let e = quiet()
        e.put(kind, dish: 4, variant: variant)
        var t = e.now
        let end = t + E.rise + 0.5
        while t < end {
            t += 1.0 / 120
            e.advance(to: t)
            let (rep, g) = newSheet(Int(988 * sc), Int((H + pad) * sc))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            drawTopDown(g, origin: .zero, scale: sc, height: H + pad) {
                let cg = NSGraphicsContext.current!.cgContext
                cg.translateBy(x: 0, y: pad)
                for c in e.critters { GermSmashArt.drawCritter(c, x: e.layout.center(c.dish), t: t) }
            }
            NSGraphicsContext.restoreGraphicsState()
            let data = rep.bitmapData!
            rowLoop: for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 40 {
                    let pt = CGFloat(y) / sc - pad
                    if pt < top { top = pt; worst = name }
                    break rowLoop
                }
            }
        }
    }
    check("every critter, even at the top of its pop, stays under the bar's top edge", top >= 0,
          String(format: "(highest pixel %.1f pt from the top: the %@)", top, worst))
}

do {
    // a frame's cost at the busiest: five critters, a whoosh, popups, the message, the HUD
    let e = quiet(width: 988)
    for d in [0, 1, 6, 7, 8] { e.put(.germ, dish: d, variant: d % 2) }
    let g = e.put(.good, dish: 3)
    e.advance(to: e.now + 0.3)
    e.tap(x: e.layout.center(live(e, g)!.dish), at: e.now)
    e.put(.sanitizer, dish: 5)
    e.advance(to: e.now + 0.3)
    e.tap(x: e.layout.center(5), at: e.now)
    e.advance(to: e.now + 0.15)
    let (_, ctx) = newSheet(Int(988 * 2), Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    let n = 300, t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(ctx, origin: .zero, scale: 2, height: H) { GermSmashArt.draw(e, in: NSRect(x: 0, y: 0, width: 988, height: H)) } }
    NSGraphicsContext.restoreGraphicsState()
    let busy = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
    // a typical frame: three germs up, nothing else
    let q = quiet(width: 988)
    for d in [1, 4, 7] { q.put(.germ, dish: d, variant: d % 2) }
    q.advance(to: q.now + 0.5)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    let t1 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<n { drawTopDown(ctx, origin: .zero, scale: 2, height: H) { GermSmashArt.draw(q, in: NSRect(x: 0, y: 0, width: 988, height: H)) } }
    NSGraphicsContext.restoreGraphicsState()
    let typical = (CFAbsoluteTimeGetCurrent() - t1) / Double(n) * 1000
    print(String(format: "  frame cost at 988 pt, 2x: %.2f ms typical (%.1f%% of a core at 30 fps), %.2f ms at the busiest (%.1f%%); only while a game is moving",
                 typical, typical * 30 / 10, busy, busy * 30 / 10))
    check("a typical frame costs under 1.5 ms", typical < 1.5, String(format: "(%.2f ms)", typical))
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
// close-ups: the left and right halves of the 988 bar, magnified 2x (nearest neighbour)
for (half, x0) in [("left", 0), ("right", 494)] as [(String, CGFloat)] {
    let mag: CGFloat = 2, rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(494 * 2 * mag) + 40, Int(rowH * CGFloat(scenes.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in scenes.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.name, 20, y0 + H * 2 * mag + 6, size: 15)
        let full = render(s.make(988), width: 988).cgImage!
        let crop = full.cropping(to: CGRect(x: x0 * 2, y: 0, width: 494 * 2, height: H * 2))!
        g.cgContext.draw(crop, in: CGRect(x: 20, y: y0, width: 494 * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path(half))
}
// the critters close up: real size (2x) magnified 6x
do {
    let cw: CGFloat = 40, zoom: CGFloat = 6
    let shots: [(String, (E) -> Void)] = [
        ("green germ", { e in e.put(.germ, dish: 4, variant: 0); e.advance(to: e.now + 0.6) }),
        ("purple germ", { e in e.put(.germ, dish: 4, variant: 1); e.advance(to: e.now + 0.6) }),
        ("rising", { e in e.put(.germ, dish: 4, variant: 0); e.advance(to: e.now + 0.07) }),
        ("squish", { e in e.put(.germ, dish: 4, variant: 0); e.advance(to: e.now + 0.6); e.tap(x: e.layout.center(4), at: e.now); e.advance(to: e.now + 0.06) }),
        ("good guy", { e in e.put(.good, dish: 4); e.advance(to: e.now + 0.6) }),
        ("good guy hit", { e in e.put(.good, dish: 4); e.advance(to: e.now + 0.6); e.tap(x: e.layout.center(4), at: e.now); e.advance(to: e.now + 0.1) }),
        ("sanitizer", { e in e.put(.sanitizer, dish: 4); e.advance(to: e.now + 0.6) }),
        ("empty dish", { e in e.advance(to: e.now + 0.6) }),
    ]
    let (close, cg) = newSheet(Int(CGFloat(shots.count) * (cw * 2 * zoom + 16)) + 16, Int(H * 2 * zoom) + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: close.pixelsWide, height: close.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let e = quiet(width: 988)
        s.1(e)
        let full = render(e, width: 988).cgImage!
        let crop = full.cropping(to: CGRect(x: (e.layout.center(4) - cw / 2) * 2, y: 0, width: cw * 2, height: H * 2))!
        let ox = 16 + CGFloat(i) * (cw * 2 * zoom + 16)
        cg.cgContext.draw(crop, in: CGRect(x: ox, y: 10, width: cw * 2 * zoom, height: H * 2 * zoom))
        label(s.0, ox, H * 2 * zoom + 16, size: 16)
    }
    NSGraphicsContext.restoreGraphicsState()
    save(close, path("critters"))
}

// ============================================================ 7. a simulated game as a GIF (a ~200 ms player)
do {
    // pick a game that shows everything: a sanitizer used, a good guy smashed, a x3 combo, over within a minute
    var gifPlayer = Player()
    gifPlayer.lapse = 0.07
    gifPlayer.goodMistake = 0.35
    var chosen: UInt64 = 1
    for s in 1...400 {
        let r = play(seed: UInt64(s), player: gifPlayer, maxSeconds: 80)
        if r.sanitizers >= 1 && r.goodHits >= 1 && r.maxMult >= 3 && r.seconds > 28 && r.seconds < 50 { chosen = UInt64(s); break }
    }
    let fps = 15.0
    var frames: [CGImage] = []
    var nextFrame = 0.0
    var last: E?
    let res = play(seed: chosen, player: gifPlayer, maxSeconds: 80, fps: 60) { e, t in
        last = e
        if t >= nextFrame { frames.append(render(e, width: 988).cgImage!); nextFrame = t + 1 / fps }
    }
    // the game-over screen for a few seconds
    if let e = last {
        var t = e.now
        for _ in 0..<Int(3.5 * fps) { t += 1 / fps; e.advance(to: t); frames.append(render(e, width: 988).cgImage!) }
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("game", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print(String(format: "\nGIF: game #%d, %.0f s, score %d, %d smashed, %d sanitizer(s), %d good guy(s) smashed, best x%d; %d frames at %.0f fps",
                 chosen, res.seconds, res.score, res.smashed, res.sanitizers, res.goodHits, res.maxMult, frames.count, fps))
}

defaults.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
      + "\nwrote \(outPath), -572.png, -left.png, -right.png, -critters.png and -game.gif")
if failures > 0 { exit(1) }
