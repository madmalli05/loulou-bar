import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// Manakish Bakery, proved offscreen: the view exactly as the app builds it (`ManakishView()`) and wired to take taps;
// the layout at every width from 572 to 1000 pt; the rules on a virtual clock (the heat in closed form, the bake's
// stages, stretching, the topping strip by strip, what a manousheh is, its stars, the orders, patience, mistakes, the
// cat, the dough coming down the counter); every DRAG PATH with simulated touches through the view itself (stretch,
// top, the peel in, out at golden, to the customer, back to the pass, the oven full, raw refused) and the release action
// paired with its touch in every order (one finger, one action), taps alone as the fallback; the clock (60 fps only
// while a day is on; nothing on the title, at rest after the end card, while waiting to carry on, while paused) and a
// pause that freezes the day; the same day at any frame rate; FAIRNESS with bots: a perfect player never makes a
// mistake at full speed over many days at both widths, a human-like one lasts a while, an idle one is sent home;
// both hosts; a frame's cost (2x bitmap and a layer-backed window); FULL RESOLUTION (the furn cached at >= 2 px per pt
// even through a 1x context, matching the vectors); stills of every state at real size at 988 and 572 pt, close-ups,
// the cast, and a GIF of a bot's day.
//   bash tools/preview.sh game_manakish /path/out.png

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

let H: CGFloat = 30
let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }
func seeded(_ seed: UInt64) -> () -> Double {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func meanDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var total = 0.0; let n = a.bytesPerRow * a.pixelsHigh
    for k in 0..<n { total += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
    return total / Double(n)
}
struct Rng {
    var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(1e-9, next()), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) }
}

typealias E = ManakishEngine
typealias L = ManakishLayout

func render(_ e: E, width W: CGFloat, scale s: CGFloat = 2, extras: ManakishArt.Extras = .init()) -> NSBitmapImageRep {
    let (rep, g) = newSheet(Int(W * s), Int(H * s))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: s, height: H) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        ManakishArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H), extras: extras)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let full = [Double](repeating: 1.4, count: L.bins)
func halves(_ a: Double, _ b: Double) -> [Double] { (0..<L.bins).map { $0 < L.bins / 2 ? a : b } }


// ============================================================ 1. the view as the app builds it
print("the view as the app builds it (ManakishView(), nothing else):")
do {
    let v = ManakishView()
    check("ManakishView() is wired to take taps (tapViewWiringProblem)", tapViewWiringProblem(v) == nil, "(\(tapViewWiringProblem(v) ?? "no problem"))")
    check("...and as a game (gameWiringProblem)", gameWiringProblem(v) == nil)
    check("a borderless top-down button, 988 x 30 pt, its action its own, asking for the bar's touches",
          v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped && !v.isBordered && v.title.isEmpty && v.target === v
          && v.action != nil && v.wantsLayer && v.allowedTouchTypes.contains(.direct))
    check("it starts paused, with no timer, on the title screen", v.paused && v.frameInterval == nil && v.engine.phase == .title)
    let viaFrame = ManakishView(frame: NSRect(x: 0, y: 0, width: 572, height: 30))
    check("init(frame:) does the same setup (572 pt)", tapViewWiringProblem(viaFrame) == nil && viaFrame.engine.width == 572)
    let made: ManakishView.Type = ManakishView.self
    let generic = made.init()
    check("built through its type (as a factory would): wired too", tapViewWiringProblem(generic) == nil && generic.frame.width == 988)
    let asBarGame: BarGameView = ManakishView()
    check("it is a BarGame (paused, onExit, onTouch, onHaptic, framesDrawn)", asBarGame.paused && asBarGame.framesDrawn == 0)
}

// ============================================================ 2. the layout
print("\nthe layout, at every width from 572 to 1000 pt:")
do {
    var problems: [String] = []
    for w in stride(from: 572.0, through: 1000.0, by: 4.0).map({ CGFloat($0) }) {
        let l = L(width: w)
        let order: [(String, CGFloat, CGFloat)] = [("back", 0, L.backWidth), ("bowls", l.bowlX[0] - l.bowlW / 2, l.bowlX[3] + l.bowlW / 2),
            ("tray", l.tray.minX, l.tray.maxX), ("station", l.station.minX, l.station.maxX), ("oven", l.oven.minX, l.oven.maxX),
            ("pass", l.pass.minX, l.pass.maxX), ("street", l.street.minX, w)]
        for i in 1..<order.count where order[i].1 < order[i - 1].2 - 0.01 { problems.append("\(Int(w)): \(order[i].0) overlaps \(order[i - 1].0)") }
        if l.queue.count < 3 { problems.append("\(Int(w)): only \(l.queue.count) places in the queue") }
        if (l.queue.last ?? 0) + 9 > w { problems.append("\(Int(w)): the queue runs off the bar") }
        if l.capacity < 3 { problems.append("\(Int(w)): capacity \(l.capacity)") }
        for (i, s) in l.slots.enumerated() where i > 0 && s - l.slots[i - 1] < l.pieD + 2 { problems.append("\(Int(w)): oven slots too close") }
        for s in l.slots where s - l.pieD / 2 < l.mouth.minX || s + l.pieD / 2 > l.mouth.maxX { problems.append("\(Int(w)): a slot sticks out of the mouth") }
        for s in l.passSlots where s - l.pieD / 2 < l.pass.minX || s + l.pieD / 2 > l.pass.maxX { problems.append("\(Int(w)): a pass place sticks out") }
        if l.station.width < l.pieD + 8 { problems.append("\(Int(w)): the slab is narrower than a manousheh") }
        let r = ManakishArt.ticketRect(l, place: CGFloat(l.tickets - 1))
        if r.maxX > l.board.maxX - 1 { problems.append("\(Int(w)): the last ticket sticks out of the board") }
        // every x lands in the zone it should
        for x in stride(from: 0, to: w, by: 0.5) {
            let z = l.zone(at: CGFloat(x))
            let ok: Bool = {
                switch z {
                case .back: return x < L.backWidth
                case .bowl(let i): return abs(CGFloat(x) - l.bowlX[i]) <= l.bowlW / 2 + 4
                case .tray: return CGFloat(x) >= l.tray.minX - 3 && CGFloat(x) <= l.tray.maxX + 3
                case .station: return CGFloat(x) >= l.station.minX - 3 && CGFloat(x) <= l.mouth.minX
                case .oven(let s): return abs(CGFloat(x) - l.slots[s]) <= (l.pieD + 6) / 2 + 12
                case .pass(let s): return abs(CGFloat(x) - l.passSlots[s]) <= (l.pieD + 4) / 2 + 8
                case .street: return CGFloat(x) >= l.pass.maxX
                }
            }()
            if !ok { problems.append("\(Int(w)): x \(x) -> \(z)"); break }
        }
    }
    check("everything in order left to right, nothing overlapping, inside the bar; every x goes to the right thing", problems.isEmpty,
          problems.isEmpty ? "(108 widths)" : "(\(problems.count): \(problems.prefix(3)))")
    let a = L(width: 988), b = L(width: 572)
    check("her bar (988 pt): 3 oven places, 3 on the pass, 5 orders at once; 572 pt: 2, 2, 3",
          a.slots.count == 3 && a.passSlots.count == 3 && a.capacity == 5 && b.slots.count == 2 && b.passSlots.count == 2 && b.capacity == 3,
          "(988: manousheh \(a.pieD) pt, \(a.tickets) tickets, \(a.queue.count) queue places; 572: \(b.pieD) pt, \(b.tickets) tickets)")
}

// ============================================================ 3. the rules
print("\nthe rules (virtual clock):")
do {
    // the heat, in closed form
    var worst = 0.0
    for h in stride(from: 0.0, through: 60.0, by: 0.37) { worst = max(worst, abs(E.heat(at: E.heatTime(h)) - h)) }
    let numeric: Double = { var s = 0.0; var t = 0.0; let dt = 0.0005; while t < 250 { s += dt / E.burnTime(at: t + dt / 2); t += dt }; return s }()
    check("the heat in closed form: heatTime inverts heat, and it matches the bake rate integrated step by step",
          worst < 1e-9 && abs(numeric - E.heat(at: 250)) < 1e-4, String(format: "(inverse %.1e; integral %.5f vs %.5f)", worst, numeric, E.heat(at: 250)))
    let e = E(width: 988); e.autoCustomers = false; e.start(at: 0); e.debugClearStation()
    let p = e.debugPie(.oven(0), cover: [.zaatar: full], at: 0)
    let q = e.pie(p)!
    check("at the start (the oven already warming up) a manousheh is golden after 5.2 s, perfect 6.4 ... 8.6 s (2.2 s), toasty at 9.9 s, burnt at 12.3 s",
          abs(q.goldenAt - 5.21) < 0.01 && abs(q.perfectAt - 6.44) < 0.01 && abs(q.perfectEndsAt - 8.64) < 0.01 && abs(q.toastyAt - 9.85) < 0.01 && abs(q.burnAt - 12.27) < 0.01,
          String(format: "(%.2f, %.2f-%.2f, %.2f, %.2f)", q.goldenAt, q.perfectAt, q.perfectEndsAt, q.toastyAt, q.burnAt))
    let f = E(width: 988); f.autoCustomers = false; f.start(at: 0); f.advance(to: 200); f.debugClearStation()
    let r = f.pie(f.debugPie(.oven(0), cover: [.zaatar: full], at: 200))!
    check("at full speed (2.5 min in) the oven is hotter: perfect after 3.64 ... 4.9 s, burnt at 7 s (a 1.26 s window)",
          abs(r.perfectAt - 203.64) < 0.01 && abs(r.perfectEndsAt - 204.9) < 0.01 && abs(r.burnAt - 207.0) < 0.01,
          String(format: "(%.2f ... %.2f, burnt %.2f)", r.perfectAt - 200, r.perfectEndsAt - 200, r.burnAt - 200))
    check("the stages: raw < 0.42 <= golden, perfect 0.52 ... 0.70, toasty from 0.80, burnt at 1",
          E.stage(0.41) == .raw && E.stage(0.42) == .golden && E.stage(0.52) == .perfect && E.stage(0.699) == .perfect
          && E.stage(0.75) == .golden && E.stage(0.80) == .toasty && E.stage(1.0) == .burnt)
}
do {
    // stretching by dragging, strip-by-strip topping by dragging, the kinds, the stars
    let e = E(width: 988); e.autoCustomers = false; e.start(at: 0)
    e.advance(to: 1)
    let c = e.layout.stationX, D = e.layout.pieD
    check("a dough ball rolls down the counter onto the slab at the start", e.stationPie?.place == .station && e.stationPie?.stretch == 0)
    let id = e.stationPie!.id
    // one pass across it: a fraction; back and forth: flat
    e.begin(1, x: c - 30, at: 1); e.move(1, x: c + 30, at: 1.15)
    let one = e.pie(id)!.stretch
    var x = c + 30, dir: CGFloat = -1, tt = 1.15
    while e.pie(id)!.stretch < 1 && tt < 4 { tt += 0.15; x += dir * 60; dir = -dir; e.move(1, x: x, at: tt) }
    e.end(1, x: x, at: tt + 0.02)
    let passes = Int(((tt - 1) / 0.15).rounded())
    check("drag across the dough: one 60 pt pass stretches it part way; back and forth, \(passes) passes, it is flat",
          one > 0.2 && one < 0.6 && e.pie(id)!.stretch == 1 && passes >= 2 && passes <= 4, String(format: "(one pass %.2f; flat after %d)", one, passes))
    let g = E(width: 988); g.autoCustomers = false; g.start(at: 0); g.advance(to: 1)
    let gid = g.stationPie!.id
    for k in 0..<3 { g.tap(x: g.layout.stationX, at: 1 + Double(k) * 0.3) }
    check("taps stretch it too: three of them", g.pie(gid)!.stretch == 1)
    for k in 0..<2 { g.tap(x: g.layout.bowlX[0], at: 2 + Double(k) * 0.3) }
    let tapped = E.topping(g.pie(gid)!, for: .zaatar)
    check("two taps on a bowl sprinkle its middle: a za'atar manousheh to serve, but no topping star (the edges want a drag)",
          E.kind(g.pie(gid)!) == .order(.zaatar) && !tapped.star && tapped.good >= 5, "(\(tapped.good) of 12 strips well covered)")
    // a drag far from the dough does not stretch it
    let h = E(width: 988); h.autoCustomers = false; h.start(at: 0); h.advance(to: 1)
    h.begin(1, x: h.layout.station.minX - 1, at: 1); h.move(1, x: h.layout.station.minX + 1, at: 1.1); h.end(1, x: h.layout.station.minX + 1, at: 1.2)
    check("a finger at the slab's edge, away from the ball, barely stretches it", h.stationPie!.stretch < 0.05)

    // the topping
    let r = D / 2
    e.begin(2, x: e.layout.bowlX[0], at: 5)
    check("a finger on a bowl picks it up", e.holds[2]?.grab == .bowl(.zaatar))
    e.move(2, x: c - r - 6, at: 5.2)
    e.move(2, x: c + r + 6, at: 5.45)
    let afterOne = e.pie(id)!.cover[0]
    e.move(2, x: c - r - 6, at: 5.7)
    e.end(2, x: c - r - 6, at: 5.72)
    let afterTwo = e.pie(id)!.cover[0]
    check("one pass of the bowl over the whole dough lays half a good covering on every strip (0.5)", afterOne.allSatisfy { abs($0 - 0.5) < 0.03 },
          "(\(afterOne.map { String(format: "%.2f", $0) }.joined(separator: " ")))")
    check("there and back: every strip well covered (0.8 ... 2.3), a za'atar manousheh with its topping star",
          afterTwo.allSatisfy { $0 >= E.goodFrom && $0 <= E.goodTo } && E.kind(e.pie(id)!) == .order(.zaatar) && E.topping(e.pie(id)!, for: .zaatar).star)
    check("...and it is the same at any speed: a slow pass lays what a fast one does", { () -> Bool in
        let s = E(width: 988); s.autoCustomers = false; s.start(at: 0); s.advance(to: 1)
        let sid = s.debugSetStation(stretch: 1)
        s.begin(1, x: s.layout.bowlX[0], at: 2); s.move(1, x: c - r - 6, at: 2.1)
        var xx = c - r - 6, tt2 = 2.1
        while xx < c + r + 6 { xx += 2; tt2 += 0.01; s.move(1, x: xx, at: tt2) }      // 200 pt/s in 2 pt steps
        s.end(1, x: xx, at: tt2)
        let a = s.pie(sid)!.cover[0]
        // the dwell over the trip is small: 0.45/s over 0.33 s spread over the strips
        return a.allSatisfy { $0 > 0.5 && $0 < 0.62 }
    }())
    // holding still over one spot heaps it there
    let hp = E(width: 988); hp.autoCustomers = false; hp.start(at: 0); hp.advance(to: 1)
    let hid = hp.debugSetStation(stretch: 1)
    hp.begin(1, x: hp.layout.bowlX[1], at: 2); hp.move(1, x: c, at: 2.2)
    hp.advance(to: 7.2)
    hp.end(1, x: c, at: 7.2)
    let heaped = E.topping(hp.pie(hid)!, for: .jebneh)
    check("the bowl held still over the middle for 5 s heaps it there (and leaves the edges bare): no topping star",
          heaped.heaped >= 2 && !heaped.star && hp.pie(hid)!.cover[1][0] < E.goodFrom, "(\(heaped.heaped) heaped, \(heaped.good) good)")
    // half and half, either way round
    for (zLeft, name) in [(true, "za'atar left"), (false, "cheese left")] {
        let n = E(width: 988); n.autoCustomers = false; n.start(at: 0); n.advance(to: 1)
        let nid = n.debugSetStation(stretch: 1)
        let (first, second) = zLeft ? (0, 1) : (1, 0)
        for (k, bowl) in [first, second].enumerated() {
            let lo = k == 0 ? c - r - 6 : c + 0.5, hi = k == 0 ? c - 0.5 : c + r + 6
            n.begin(10 + k, x: n.layout.bowlX[bowl], at: 2 + Double(k)); n.move(10 + k, x: lo, at: 2.2 + Double(k))
            n.move(10 + k, x: hi, at: 2.4 + Double(k)); n.move(10 + k, x: lo, at: 2.6 + Double(k)); n.end(10 + k, x: lo, at: 2.62 + Double(k))
        }
        let pie = n.pie(nid)!
        check("half-half (\(name)): za'atar on one half, cheese on the other is nos w nos, with its topping star",
              E.kind(pie) == .order(.nosNos) && E.topping(pie, for: .nosNos).star, "(\(E.topping(pie, for: .nosNos)))")
    }
    // the kinds
    func kindOf(_ c: [E.Topping: [Double]]) -> E.Kind { var p = E.Pie(id: 1, place: .station, placedAt: 0); for (k, v) in c { p.cover[k.rawValue] = v }; return E.kind(p) }
    check("what it is: nothing = plain bread; one topping = that order; za'atar + cheese = half-half; anything else = a mix nobody ordered",
          kindOf([:]) == .plain && kindOf([.lahm: full]) == .order(.lahm) && kindOf([.kishk: full]) == .order(.kishk)
          && kindOf([.jebneh: full]) == .order(.jebneh) && kindOf([.zaatar: full, .jebneh: full]) == .order(.nosNos)
          && kindOf([.zaatar: full, .kishk: full]) == .mixed && kindOf([.zaatar: full, .kishk: [0.3] + [Double](repeating: 0, count: 11)]) == .order(.zaatar))
    var pp = E.Pie(id: 1, place: .station, placedAt: 0); pp.cover[0] = full
    check("stars: served golden 1, baked perfectly +1, well topped +1",
          E.stars(pp, bake: 0.45, for: .zaatar) == 2 && E.stars(pp, bake: 0.6, for: .zaatar) == 3 && E.stars(pp, bake: 0.85, for: .zaatar) == 2
          && E.stars({ var x = pp; x.cover[0] = halves(1.4, 0); return x }(), bake: 0.6, for: .zaatar) == 2)
}
do {
    // the peel: into the oven by dragging; short of it, back to the slab; the oven full; the next dough rolls in
    let e = E(width: 988); e.autoCustomers = false; e.start(at: 0); e.advance(to: 1)
    let L0 = e.layout
    let a = e.debugSetStation(stretch: 1, cover: [.zaatar: full])
    e.begin(1, x: L0.stationX + 3, at: 2)
    check("a finger on a flat manousheh picks it up on the peel", e.pie(a)?.place == .held(1))
    e.move(1, x: L0.stationX + 30, at: 2.1)
    e.end(1, x: L0.stationX + 30, at: 2.15)
    e.advance(to: 2.5)
    check("dropped short of the oven, it slides back onto the slab", e.pie(a)?.place == .station)
    e.begin(1, x: L0.stationX, at: 3); e.move(1, x: L0.slots[1], at: 3.2); e.end(1, x: L0.slots[1], at: 3.22)
    check("dragged into the oven, it goes into the place under it", e.pie(a)?.place == .oven(1))
    e.advance(to: 3.22 + E.doughDelay + E.doughRoll + 0.01)
    check("...and the next dough rolls down onto the slab", e.stationPie?.place == .station && e.stationPie?.id != a)
    // fill the oven, then try one more
    _ = e.debugSetStation(stretch: 1, cover: [.jebneh: full])
    e.debugPie(.oven(0), cover: [.lahm: full]); e.debugPie(.oven(2), cover: [.kishk: full])
    let s = e.stationPie!.id
    e.begin(2, x: L0.stationX, at: 5); e.move(2, x: L0.slots[0], at: 5.2); e.end(2, x: L0.slots[0], at: 5.22)
    check("with the oven full it comes back to the slab ('the oven is full')", e.pie(s)?.place == .station && e.popups.contains { $0.kind == .ovenFull })
    // the system takes a touch: it goes back
    let cx = E(width: 988); cx.autoCustomers = false; cx.start(at: 0); cx.advance(to: 1); cx.debugClearStation()
    cx.addCustomer(order: .lahm, at: 1, look: 2)
    let cl = cx.debugPie(.oven(1), cover: [.lahm: full], bake: 0.6)
    cx.begin(5, x: cx.layout.slots[1], at: 2); cx.move(5, x: cx.layout.street.minX + 20, at: 2.3); cx.end(5, x: cx.layout.street.minX + 20, at: 2.31, cancelled: true)
    check("a touch the system cancels mid-drag: the manousheh goes back into its place, nobody is served", cx.pie(cl)?.place == .oven(1) && cx.served == 0)
    // a tap slides it into the first free place
    let t2 = E(width: 988); t2.autoCustomers = false; t2.start(at: 0); t2.advance(to: 1)
    let b = t2.debugSetStation(stretch: 1, cover: [.zaatar: full])
    t2.debugPie(.oven(0), cover: [.lahm: full])
    t2.tap(x: t2.layout.stationX, at: 2)
    check("a tap on a flat one slides it into the first free place", t2.pie(b)?.place == .oven(1))
}
do {
    // out of the oven and to the customer
    let e = E(width: 988); e.autoCustomers = false; e.start(at: 0); e.advance(to: 0.5)
    let L0 = e.layout
    e.debugClearStation()
    let cz = e.addCustomer(order: .zaatar, at: 0.5, look: 1)
    let cj = e.addCustomer(order: .jebneh, at: 0.5, look: 2)
    let z = e.debugPie(.oven(0), cover: [.zaatar: full], at: 0.5)
    var events: [E.Event] = []
    e.onEvent = { events.append($0) }
    e.advance(to: e.pie(z)!.perfectAt + 0.5)
    check("a light haptic's event as it turns perfect", events.contains(.perfect(slot: 0)))
    let t0 = e.now
    e.begin(1, x: L0.slots[0] + 4, at: t0)
    let held = e.pie(z)!
    check("a finger on it in the oven takes it out on the peel: its baking stops", held.place == .held(1) && E.stage(held.bakeBase) == .perfect)
    e.move(1, x: L0.pass.midX, at: t0 + 0.2)
    e.advance(to: t0 + 5)
    check("held out of the oven for 5 s, it does not bake on", abs(e.bake(e.pie(z)!, at: e.now) - held.bakeBase) < 1e-9)
    e.move(1, x: L0.street.minX + 30, at: t0 + 5.2); e.end(1, x: L0.street.minX + 30, at: t0 + 5.25)
    let served = e.customers.first { $0.id == cz }!
    check("slid to the customers: the one who ordered za'atar takes it: 3 stars (perfect, well topped), they leave happy, a light haptic's event",
          e.score == 3 && served.mood == .leaving(happy: true) && served.stars == 3 && events.contains(.served(stars: 3))
          && e.customers.first { $0.id == cj }!.mood == .waiting)
    // raw: refused, back on the pass
    let j = e.debugPie(.pass(1), cover: [.jebneh: full], bake: 0.2)
    e.begin(2, x: L0.passSlots[1], at: e.now + 0.1); e.move(2, x: L0.street.minX + 20, at: e.now + 0.3); e.end(2, x: L0.street.minX + 20, at: e.now + 0.3)
    e.advance(to: e.now + 0.5)
    check("raw: 'Ni2a!', and it slides back to the pass", e.customers.first { $0.id == cj }!.said == .raw && { if case .pass = e.pie(j)!.place { return true }; return false }())
    // back into the oven from the pass
    e.begin(3, x: L0.passSlots[1], at: e.now + 0.1); e.move(3, x: L0.slots[2], at: e.now + 0.4); e.end(3, x: L0.slots[2], at: e.now + 0.4)
    check("dragged from the pass back into the oven, it bakes on from where it was", e.pie(j)!.place == .oven(2) && abs(e.bake(e.pie(j)!, at: e.now) - 0.2) < 0.01)
    // nobody's order: the front customer says so, it waits on the pass
    let k = e.debugPie(.pass(0), cover: [.kishk: full], bake: 0.6)
    e.begin(4, x: L0.passSlots[0], at: e.now + 0.1); e.move(4, x: L0.street.minX + 20, at: e.now + 0.3); e.end(4, x: L0.street.minX + 20, at: e.now + 0.3)
    check("nobody ordered kishk: 'La2, mish hayda!', and it waits on the pass", { if case .pass = e.pie(k)!.place { return true }; return false }()
          && e.customers.first { $0.id == cj }!.said == .notMine)
    // a tap on the pass serves it if someone wants it
    let j2 = e.debugPie(.pass(2), cover: [.jebneh: full], bake: 0.6)
    let before = e.score
    e.tap(x: L0.passSlots[2], at: e.now + 0.1)
    check("a tap on a baked one on the pass hands it to whoever ordered it", e.pie(j2).map { if case .served = $0.place { return true }; return false } ?? true && e.score == before + 3)
    // a tap on one in the oven takes it out onto the pass
    let l = e.debugPie(.oven(0), cover: [.lahm: full], bake: 0.5)
    e.tap(x: L0.slots[0], at: e.now + 0.1)
    check("a tap on one in the oven puts it on the pass", { if case .pass = e.pie(l)!.place { return true }; return false }())
}
do {
    // the oven burns what is left in it; the cat takes what nobody ordered
    let e = E(width: 988); e.autoCustomers = false; e.start(at: 0); e.advance(to: 0.5); e.debugClearStation()
    var events: [E.Event] = []
    e.onEvent = { events.append($0) }
    let b = e.debugPie(.oven(1), cover: [.kishk: full], at: 0.5)
    e.advance(to: 12.9)
    check("left in the oven it burns at 12.8 s: a mistake, a firm haptic's event", e.mistakes == 1 && e.burnt == 1 && events.contains(.burnt(mistakes: 1))
          && { if case .burning = e.pie(b)!.place { return true }; return false }())
    let smoking = e.pie(b) != nil
    e.advance(to: 12.9 + E.burntLinger)
    check("...it smokes for 1.3 s, then it is thrown out and its place is free", smoking && e.pie(b) == nil && e.ovenPie(1) == nil)
    let m = e.debugPie(.pass(0), cover: [.kishk: full], bake: 0.6, at: e.now)
    let m0 = e.now
    e.advance(to: m0 + E.catWait - 0.1)
    let still = e.pie(m) != nil
    e.advance(to: m0 + E.catWait + 0.1)
    check("a manousheh nobody ordered sits on the pass 18 s, then the street cat takes it (miaw)", still && e.pie(m) == nil && e.catMeals == 1)
    e.addCustomer(order: .lahm, at: e.now, look: 3)
    let w = e.debugPie(.pass(1), cover: [.lahm: full], bake: 0.6, at: e.now)
    e.advance(to: e.now + E.catWait + 3)
    check("...but never one somebody is waiting for", e.pie(w) != nil)
}
do {
    // orders: they come, they wait, they walk out; three mistakes end the day
    let e = E(width: 988); e.random = seeded(5); e.start(at: 0)
    var events: [E.Event] = []
    e.onEvent = { events.append($0) }
    var most = 0, under = true
    var t = 0.0
    while e.phase == .playing && t < 400 { t += 0.05; e.advance(to: t); most = max(most, e.waiting.count); if e.waiting.count > e.layout.capacity { under = false } }
    let firstTwo = e.customers.isEmpty ? [] : []
    _ = firstTwo
    check("nobody serving: orders stack up to the board's 5 and no more", most == 5 && under, "(most \(most))")
    let outs = events.filter { if case .walkedOut = $0 { return true }; return false }.count
    check("nobody serving: three customers walk out, three mistakes, the day ends (in about a minute and a half)",
          e.phase == .over && outs == 3 && e.mistakes == 3 && e.overAt > 60 && e.overAt < 110, String(format: "(over at %.0f s)", e.overAt))
    check("the end: taps ignored for 1 s, then a tap starts a new day", { () -> Bool in
        e.advance(to: e.overAt + 0.5); e.tap(x: 500, at: e.overAt + 0.5)
        let ignored = e.phase == .over
        e.tap(x: 500, at: e.overAt + 1.05)
        return ignored && e.phase == .playing && e.mistakes == 0 && e.score == 0
    }())
    // the first orders are the easy ones
    let f = E(width: 988); f.random = seeded(6); f.start(at: 0)
    f.advance(to: 30)
    let firstOrders = f.customers.sorted { $0.arrived < $1.arrived }.prefix(2).map { $0.order }
    check("the first two orders are za'atar, then cheese", firstOrders == [.zaatar, .jebneh])
    // the mix over many orders, and never three of the same in a row
    var counts: [E.Order: Int] = [:], triple = false
    let g = E(width: 988); g.random = seeded(7); g.start(at: 0)
    var seen = Set<Int>()
    var lastThree: [E.Order] = []
    var tt = 0.0
    while seen.count < 600 && tt < 20000 {
        tt += 0.5; g.advance(to: tt)
        for c in g.customers where !seen.contains(c.id) {
            seen.insert(c.id); counts[c.order, default: 0] += 1
            lastThree.append(c.order); if lastThree.count > 3 { lastThree.removeFirst() }
            if lastThree.count == 3 && Set(lastThree).count == 1 { triple = true }
        }
        if g.phase == .over { g.tap(x: 500, at: tt + 1.1); tt += 1.1; lastThree = [] }
    }
    check("the mix: every kind is ordered (za'atar most), never three of the same in a row", counts.count == 5 && !triple && counts[.zaatar]! > counts[.kishk]!,
          "(\(counts.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")))")
    check("the ramp: an order every 11 s at first, 4.8 s at full speed (2.5 min in); patience 60 s, then 30 s",
          E.interval(at: 0) == 11 && abs(E.interval(at: 150) - 4.8) < 1e-9 && E.patience(at: 0) == 60 && abs(E.patience(at: 500) - 30) < 1e-9)
}
do {
    // the same day at any frame rate: a scripted day stepped at 24, 60 and 144 fps comes out the same
    func scripted(fps: Double) -> String {
        let e = E(width: 988); e.random = seeded(11); e.start(at: 0)
        var t = 0.0
        var log: [String] = []
        e.onEvent = { ev in log.append("\(ev)") }
        var gestures: [(Double, [(Double, CGFloat)])] = []       // (start, [(dt, x)])
        let L0 = e.layout, c = L0.stationX, r = L0.pieD / 2
        for k in 0..<6 {
            let t0 = 2 + Double(k) * 14
            gestures.append((t0, [(0, c - 30), (0.2, c + 30), (0.4, c - 30), (0.6, c + 30), (0.8, c - 30)]))                 // stretch
            gestures.append((t0 + 1.2, [(0, L0.bowlX[k % 2]), (0.2, c - r - 6), (0.45, c + r + 6), (0.7, c - r - 6)]))        // top
            gestures.append((t0 + 2.4, [(0, c), (0.25, L0.slots[k % 3])]))                                                  // in
            gestures.append((t0 + 9.4, [(0, L0.slots[k % 3]), (0.3, L0.street.minX + 20)]))                                 // out and serve
        }
        var key = 1
        for (t0, pts) in gestures {
            // step the clock to the gesture, then sample it at its own rate (touch events do not depend on the frames)
            while t + 1 / fps < t0 { t += 1 / fps; e.advance(to: t) }
            e.begin(key, x: pts[0].1, at: t0)
            for i in 1..<pts.count {
                let (d0, x0) = pts[i - 1], (d1, x1) = pts[i]
                var u = d0
                while u < d1 { u = min(d1, u + 1.0 / 120); e.move(key, x: x0 + (x1 - x0) * CGFloat((u - d0) / (d1 - d0)), at: t0 + u) }
            }
            e.end(key, x: pts.last!.1, at: t0 + pts.last!.0)
            t = max(t, t0 + pts.last!.0)
            key += 1
        }
        while t < 120 { t += 1 / fps; e.advance(to: t) }
        return "\(e.score) \(e.served) \(e.mistakes) | " + log.joined(separator: ",")
    }
    let a = scripted(fps: 24), b = scripted(fps: 60), c = scripted(fps: 144)
    check("the same scripted day at 24, 60 and 144 fps: the same events in the same order, the same stars", a == b && b == c,
          "(\(b.split(separator: "|").first ?? ""))")
}

// ============================================================ 4. one finger, one action (ManakishInput)
print("\none finger, one action (the touches and the button's release, in every order):")
do {
    var a = ManakishInput()
    let k1 = a.began(id: 1, x: 100, at: 0)
    _ = a.moved(id: 1, x: 300, at: 0.2)
    check("a touch that ended: its release (near where it lifted) is recognised and dropped", a.ended(id: 1, x: 300, at: 0.3) == k1 && a.release(x: 304, at: 0.35) == .ignore)
    var b = ManakishInput()
    let k2 = b.began(id: 1, x: 100, at: 0)
    let v = b.release(x: 250, at: 0.3)
    check("the release before touchesEnded: it ends that touch at the release's x; the late touchesEnded is dropped",
          v == .end(key: k2, x: 250) && b.ended(id: 1, x: 252, at: 0.32) == nil)
    var c = ManakishInput()
    check("a release with no touch at all: a plain tap there", c.release(x: 420, at: 5) == .tap(420))
    var d = ManakishInput()
    let ka = d.began(id: 1, x: 100, at: 0), kb = d.began(id: 2, x: 600, at: 0.05)
    _ = d.ended(id: 1, x: 100, at: 0.2)
    let r1 = d.release(x: 101, at: 0.25), r2 = d.release(x: 640, at: 0.4)
    check("two fingers: each release goes with its own finger", ka != kb && r1 == .ignore && r2 == .end(key: kb, x: 640))
    var e2 = ManakishInput()
    let k3 = e2.began(id: nil, x: 200, at: 0)
    _ = e2.moved(id: nil, x: 260, at: 0.1)
    check("no position on the release: it ends the open touch where it last was", e2.release(x: nil, at: 0.3) == .end(key: k3, x: 260))
    var f = ManakishInput()
    _ = f.began(id: 1, x: 300, at: 0); _ = f.ended(id: 1, x: 300, at: 0.1)
    check("a touch's claim on its release runs out after a second: a later release is a tap of its own", f.release(x: 300, at: 1.3) == .tap(300))
    var g = ManakishInput()
    _ = g.began(id: 1, x: 100, at: 0); _ = g.ended(id: 1, x: 140, at: 0.2)
    check("a release reported far from where the finger lifted still belongs to it", g.release(x: 400, at: 0.3) == .ignore)
}

// ============================================================ 5. the view: drags through it, its clock, pauses, log, haptics, best
print("\nthe view (simulated touches through it, as the bar sends them):")
let suite = "ca.loulou.manakish.preview"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
final class Rig {
    var clock: CFTimeInterval = 1000
    let view: ManakishView
    var logs: [String] = []
    var haptics: [Bool] = []
    var touches = 0
    var exits = 0
    private var nextID = 1
    init(width: CGFloat = 988, seed: UInt64 = 21, fresh: Bool = true) {
        if fresh { defaults.removePersistentDomain(forName: suite) }
        view = ManakishView()
        view.setFrameSize(NSSize(width: width, height: 30))
        view.defaults = defaults
        view.log = { [unowned self] in self.logs.append($0) }
        view.now = { [unowned self] in self.clock }
        view.engine.random = seeded(seed)
        view.onHaptic = { [unowned self] in self.haptics.append($0) }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onExit = { [unowned self] in self.exits += 1 }
    }
    var e: E { view.engine }
    func run(_ seconds: Double, fps: Double = 60, until stop: (() -> Bool)? = nil) {
        let end = clock + seconds
        while clock < end - 1e-9 { clock += 1 / fps; view.tick(); if stop?() == true { return } }
    }
    /// A finger through the view: it lands on the first x and moves through the rest at `speed` pt/s (a touch event every
    /// 1/60 s, frames ticking in between), then lifts. The button's release action follows `lag` s after touchesEnded
    /// (negative: before it; nil: never). `moves`: false = the bar sends no touchesMoved (only the landing and the lift).
    func drag(_ xs: [CGFloat], speed: CGFloat = 300, lag: Double? = 0.04, moves: Bool = true) {
        let id = AnyHashable(nextID); nextID += 1
        view.touchDown([(x: xs[0], id: id)])
        var x = xs[0]
        for target in xs.dropFirst() {
            while abs(target - x) > 0.01 {
                let step = min(abs(target - x), speed / 60)
                x += target > x ? step : -step
                clock += 1 / 60
                if moves { view.touchMove([(x: x, id: id)]) }
                view.tick()
            }
        }
        if let lag, lag < 0 { view.release(atX: x); clock += -lag }
        view.touchUp([(x: x, id: id)], cancelled: false)
        if let lag, lag >= 0 { clock += lag; view.release(atX: x) }
        view.tick()
    }
    /// A tap the bar reports only by its release.
    func tap(_ x: CGFloat) { view.release(atX: x); view.tick() }
    func stretchAll() {
        let c = e.layout.stationX
        drag([c - 30, c + 30, c - 30, c + 30, c - 30, c + 30, c - 30])
    }
    func top(_ bowl: Int, from lo: CGFloat? = nil, to hi: CGFloat? = nil) {
        let c = e.layout.stationX, r = e.layout.pieD / 2
        drag([e.layout.bowlX[bowl], lo ?? c - r - 6, hi ?? c + r + 6, lo ?? c - r - 6], speed: 220)
    }
}
do {
    let r = Rig()
    let v = r.view
    v.paused = false
    check("on the title screen: no timer at all", v.engine.phase == .title && v.frameInterval == nil)
    r.drag([500])
    check("a touch on the title starts a day: 60 fps", v.engine.phase == .playing && v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } == true)
    check("the log says touches reach the view, and the day's start", r.logs.contains("manakish: touch-down input works")
          && r.logs.contains { $0.hasPrefix("manakish: day starts at 988 pt") }, "\(r.logs)")
    r.view.engine.autoCustomers = false
    r.e.addCustomer(order: .zaatar, at: r.e.now, look: 1)
    r.run(1.0)
    let L0 = r.e.layout
    let first = r.e.stationPie!.id
    // 1. stretch it by dragging across it
    r.stretchAll()
    check("DRAG across the dough on the bar: it is stretched flat", r.e.pie(first)!.stretch == 1 && r.logs.contains("manakish: drags work (touches move)"))
    // 2. top it by dragging the za'atar bowl over it, there and back
    r.top(0)
    let p1 = r.e.pie(first)!
    check("DRAG the za'atar bowl over it: well covered, a za'atar manousheh with its topping star",
          E.kind(p1) == .order(.zaatar) && E.topping(p1, for: .zaatar).star, "(\(E.topping(p1, for: .zaatar)))")
    // 3. slide it into the oven
    r.drag([L0.stationX, L0.slots[1]])
    check("DRAG it to the right: it rides the peel into the oven (and the release that follows does nothing more)",
          r.e.pie(first)!.place == .oven(1))
    // 4. bake to golden, then take it out and on to the customer
    r.run(30, until: { r.e.pie(first).map { E.stage(r.e.bake($0, at: r.e.now)) == .perfect } ?? false })
    r.run(0.4)
    check("it turns perfect in the oven: a light haptic", r.haptics == [false], "(\(r.haptics))")
    r.drag([L0.slots[1], L0.street.minX + 24], speed: 400)
    check("DRAG it out of the oven and to the customer: served, 3 stars, another light haptic", r.e.score == 3 && r.e.served == 1 && r.haptics == [false, false],
          "(★ \(r.e.score), haptics \(r.haptics))")
    // the release before the touch's end (the drag still lands once)
    r.run(1.0)
    let second = r.e.stationPie!.id
    let c = L0.stationX
    r.drag([c - 30, c + 30, c - 30, c + 30, c - 30, c + 30, c - 30], lag: -0.02)
    r.top(1)
    r.drag([c, L0.slots[0]], lag: -0.03)
    check("when the release comes before touchesEnded: the same results, each finger acting once",
          r.e.pie(second)!.place == .oven(0) && E.kind(r.e.pie(second)!) == .order(.jebneh))
    // a release that never comes
    r.run(1.0)
    let third = r.e.stationPie!.id
    r.drag([c - 30, c + 30, c - 30, c + 30, c - 30, c + 30, c - 30], lag: nil)
    check("a drag whose release never comes still works", r.e.pie(third)!.stretch == 1)
    // touches without moves: only the landing and the lift
    r.top(2)
    r.drag([c, L0.slots[2]], moves: false)
    check("if the bar sent no moves, only the landing and the lift, the peel still lands in the oven", r.e.pie(third)!.place == .oven(2))
    // the ‹, any time
    let exitsBefore = r.exits
    r.drag([10])
    check("a touch on the ‹ (its first 28 pt) calls onExit, mid-day", r.exits == exitsBefore + 1 && r.logs.contains { $0.hasPrefix("manakish: back mid-day") })
    r.tap(14)
    check("...and so does a tap there that only the release reports", r.exits == exitsBefore + 2)
    check("every finger told the app (its idle clock)", r.touches >= 10, "(\(r.touches))")
}
do {
    // release-only: no touches at all, the game still plays with taps
    let r = Rig(seed: 3)
    ManakishView.sawTouchDown = false; ManakishView.toldReleaseOnly = false
    let v = r.view
    v.paused = false
    r.tap(500)
    v.engine.autoCustomers = false
    r.e.addCustomer(order: .jebneh, at: r.e.now, look: 2)
    r.run(1)
    let L0 = r.e.layout
    let id = r.e.stationPie!.id
    for _ in 0..<3 { r.tap(L0.stationX); r.clock += 0.2 }
    for _ in 0..<2 { r.tap(L0.bowlX[1]); r.clock += 0.2 }
    r.tap(L0.stationX)
    let inOven = r.e.pie(id)?.place
    r.run(30, until: { r.e.pie(id).map { E.stage(r.e.bake($0, at: r.e.now)) == .perfect } ?? false }); r.run(0.3)
    r.tap(L0.slots[0])
    let onPass: Bool = { if case .pass = r.e.pie(id)!.place { return true }; return false }()
    if case .pass(let s) = r.e.pie(id)!.place { r.tap(L0.passSlots[s]) }
    check("TAPS ALONE (the release, no touches): stretch x3, sprinkle x2, into the oven, out onto the pass, served (2 stars: perfect, but the edges bare)",
          inOven == .oven(0) && onPass && r.e.served == 1 && r.e.score == 2, "(★ \(r.e.score))")
    check("the log says so once: release-only input", r.logs.filter { $0 == "manakish: release-only input (taps, no touches)" }.count == 1)
}
do {
    // the clock: 60 fps only while a day is on; pause freezes it; carry on with a tap
    let r = Rig(seed: 5)
    let v = r.view
    v.paused = false
    r.tap(500)
    v.engine.autoCustomers = false
    r.run(1)
    r.e.debugClearStation()
    let p = r.e.debugPie(.oven(0), cover: [.zaatar: full])
    // a finger is carrying it out toward the street when the bar is put away
    v.touchDown([(x: r.e.layout.slots[0], id: AnyHashable(900))])
    r.clock += 0.1
    v.touchMove([(x: r.e.layout.street.minX + 20, id: AnyHashable(900))])
    let bakeAt = r.e.bake(r.e.pie(p)!, at: v.gameClock())
    v.paused = true
    check("put away mid-drag: what she was carrying goes back where it came from (into the oven), not to a customer",
          r.e.pie(p)?.place == .oven(0) && r.e.served == 0)
    check("paused mid-day: no timer at all, logged", v.frameInterval == nil && r.logs.last?.hasPrefix("manakish: paused mid-day") == true)
    r.clock += 600
    r.run(5)
    check("paused for 10 minutes: nothing burns, nothing is drawn", r.e.pie(p).map { abs(r.e.bake($0, at: v.gameClock()) - bakeAt) < 1e-6 } == true
          && r.e.mistakes == 0)
    v.paused = false
    let drawn = v.framesDrawn
    check("back on screen: 'Paused, tap to carry on', still no timer (it waits for her)", r.e.held && v.frameInterval == nil && drawn == v.framesDrawn)
    r.clock += 30
    let exitsBefore = r.exits
    r.tap(12)
    check("while it waits to carry on, the ‹ still takes her back", r.exits == exitsBefore + 1 && r.e.held)
    r.tap(400)
    check("a tap carries on: 60 fps again, from exactly where it was", !r.e.held && v.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } == true
          && r.e.pie(p).map { abs(r.e.bake($0, at: v.gameClock()) - bakeAt) < 1e-6 } == true && r.logs.contains("manakish: carried on after a pause"))
    // to the end of the day
    r.run(40, until: { r.e.phase == .over })
    r.e.debugEnd(at: r.e.now)
    r.run(0.1)
    let overTimer = v.frameInterval
    r.run(ManakishArt.overSettles + 0.2)
    check("the end card moves at 60 fps, then holds still: no timer", overTimer != nil && v.frameInterval == nil)
    check("the log: the day's end with its stars, nothing per frame", r.logs.contains { $0.hasPrefix("manakish: day over at") }
          && r.logs.count < 12, "(\(r.logs.count) lines)")
    v.paused = true
    let n = v.framesDrawn
    r.tap(500)
    check("paused: a tap does nothing (only the ‹ works)", v.engine.phase == .over && v.framesDrawn == n)
}
do {
    // the best day is kept; the hints go once she has done each step twice
    let r = Rig(seed: 8)
    let v = r.view
    v.paused = false
    check("a first day shows every hint", v.hints == Set(ManakishHint.allCases))
    r.tap(500)
    v.engine.autoCustomers = false
    for k in 0..<2 {
        r.e.addCustomer(order: .zaatar, at: r.e.now, look: k)
        r.run(1.2)
        r.stretchAll(); r.top(0)
        let id = r.e.stationPie!.id
        r.drag([r.e.layout.stationX, r.e.layout.slots[0]])
        r.run(30, until: { r.e.pie(id).map { E.stage(r.e.bake($0, at: r.e.now)) == .perfect } ?? false }); r.run(0.3)
        r.drag([r.e.layout.slots[0], r.e.layout.street.minX + 20], speed: 400)
    }
    check("after two manakish made start to finish, no more hints (kept in game.manakish.learned)", v.hints.isEmpty
          && (defaults.array(forKey: ManakishView.learnedKey) as? [Int]) == [2, 2, 2, 2, 2], "(\(v.hints))")
    let best = defaults.integer(forKey: ManakishView.bestKey)
    check("the best day is saved as she goes, under game.manakish.best", best == r.e.score && best == 6, "(\(best))")
    let r2 = Rig(seed: 9, fresh: false)
    check("a new view reads the saved best and the hints learned", r2.e.best == 6 && r2.view.hints.isEmpty)
}

// ============================================================ 6. bots: fairness and difficulty
enum Player { case perfect, human }
struct DayResult {
    var seconds = 0.0, score = 0, served = 0, threeStars = 0, burnt = 0, walkedOut = 0, refused = 0, cat = 0
    var worstWait = 0.0
}
/// A bot plays a day through the engine's touch API: every action is a real drag (sampled at 60 Hz along its path at the
/// bot's finger speed, the clock running on while it moves), decided from what is on screen.
final class Session {
    let e: E
    let player: Player
    var rng: Rng
    var t: Double
    private var key = 1
    let speed: CGFloat
    var each: ((E) -> Void)?
    /// The human aims each one at a different moment, and now and then forgets one for a few seconds.
    private var aim: [Int: Double] = [:]
    private var lapse: [Int: Double] = [:]
    init(seed: UInt64, width: CGFloat, player: Player, engine: E? = nil, at t0: Double = 100) {
        e = engine ?? E(width: width)
        e.random = seeded(seed)
        rng = Rng(s: seed &* 7919 &+ 17)
        self.player = player
        speed = player == .perfect ? 450 : 220
        t = t0
        if e.phase != .playing { e.start(at: t) }
    }
    func step(dt: Double) { t += dt; e.advance(to: t); each?(e) }
    func wait(_ s: Double) { let end = t + s; while t < end - 1e-9 && e.phase == .playing { step(dt: min(1.0 / 60, end - t)) } }
    func noise(_ s: Double) -> CGFloat { player == .perfect ? 0 : CGFloat(rng.gauss() * s) }
    func gesture(_ xs: [CGFloat]) {
        let k = key; key += 1
        e.begin(k, x: xs[0], at: t)
        var x = xs[0]
        for target in xs.dropFirst() {
            while abs(target - x) > 0.01 {
                let s = min(abs(target - x), speed / 60); x += target > x ? s : -s
                t += 1.0 / 60; e.move(k, x: x, at: t); each?(e)
            }
        }
        e.end(k, x: x, at: t)
        step(dt: 1.0 / 60)
    }
    func react() { wait(player == .human ? max(0.12, 0.30 + rng.gauss() * 0.08) : 0.05) }

    private func target(_ p: E.Pie) -> Double {
        if player == .perfect { return 0.6 }
        if aim[p.id] == nil {
            aim[p.id] = 0.47 + 0.24 * rng.next()
            if rng.next() < 0.04 { lapse[p.id] = 2.5 + 2.5 * rng.next() }
        }
        return aim[p.id]!
    }
    /// When the bot means to take a manousheh out of the oven.
    private func outAt(_ p: E.Pie) -> Double {
        let h = p.heatFrom - p.bakeBase + target(p)
        return e.startedAt + E.heatTime(h) + (lapse[p.id] ?? 0)
    }
    private func wanted(_ p: E.Pie) -> Bool {
        guard case .order(let o) = E.kind(p) else { return false }
        return e.waiting.contains { $0.order == o }
    }
    /// The oldest order nobody is making yet.
    func nextOrder() -> E.Order? {
        var making: [E.Order: Int] = [:]
        for p in e.pies {
            switch p.place { case .served, .gone, .burning: continue; default: break }
            if case .order(let o) = E.kind(p) { making[o, default: 0] += 1 }
        }
        for c in e.waiting {
            if making[c.order, default: 0] > 0 { making[c.order]! -= 1 } else { return c.order }
        }
        return nil
    }

    /// One decision: does something (true), or nothing needs doing yet.
    func act() -> Bool {
        let L0 = e.layout
        let street = L0.street.minX + 20
        let oven = e.pies.filter { if case .oven = $0.place { return true }; return false }
        // 1. out of the oven at the moment it meant to
        for p in oven.sorted(by: { outAt($0) < outAt($1) }) where t >= outAt(p) {
            guard case .oven(let s) = p.place else { continue }
            let dest = wanted(p) ? street : L0.passSlots.indices.first { e.passPie($0) == nil }.map { L0.passSlots[$0] } ?? street
            react(); gesture([L0.slots[s] + noise(2), dest + noise(3)])
            return true
        }
        // 2. a baked one on the pass that someone is waiting for
        for p in e.pies {
            if case .pass(let s) = p.place, E.stage(p.bakeBase) != .raw, wanted(p) { react(); gesture([L0.passSlots[s] + noise(2), street + noise(3)]); return true }
        }
        guard let s = e.stationPie, s.place == .station else { return false }
        let c = L0.stationX, r = L0.pieD / 2
        // 3. nothing long when one in the oven is nearly ready (the perfect bot plans; the human only glances)
        let soon = (oven.map { outAt($0) }.min() ?? .infinity) - t
        let busy = s.stretch < 1 ? 0.45 : E.kind(s) == .plain ? 0.9 : 0.35
        if player == .perfect && soon < busy + 0.2 { return false }
        if player == .human && soon < 0.4 { return false }
        // 4. the slab: stretch, top, into the oven
        if s.stretch < 1 {
            let need = (1 - s.stretch) * Double(L0.pieD) * E.stretchTravel
            var xs: [CGFloat] = [c - 30 + noise(3)]
            var done = 0.0, dir: CGFloat = 1
            while done < need + 4 { xs.append(c + dir * (30 + noise(3))); done += 60; dir = -dir }
            react(); gesture(xs)
            return true
        }
        if E.kind(s) == .plain {
            guard let o = nextOrder() else { return false }
            let tops = o.toppings
            for (i, top) in tops.enumerated() {
                // one topping: the whole width, there and back; half-half: the left half first, then the right half
                // (reaching it over the left half spills a little there: allowed, up to 0.7 a strip)
                let (a, b): (CGFloat, CGFloat) = tops.count == 1 ? (c - r - 6, c + r + 6) : i == 0 ? (c - r - 6, c - 0.5) : (c + 0.5, c + r + 6)
                let (lo, hi) = i == 1 && tops.count == 2 ? (a, b) : (a, b)
                var xs = [L0.bowlX[top.rawValue], lo + noise(2.5), hi + noise(2.5), lo + noise(2.5)]
                if tops.count == 2 { xs = [L0.bowlX[top.rawValue]] + (i == 0 ? [lo, hi, lo] : [lo, hi, lo]).map { min(max($0 + noise(1.5), i == 0 ? c - r - 9 : c + 0.2), i == 0 ? c - 0.2 : c + r + 9) } }
                if player == .human && tops.count == 1 && rng.next() < 0.2 { xs.append(hi + noise(2.5)) }        // an extra pass now and then
                react(); gesture(xs)
            }
            return true
        }
        if let slot = L0.slots.indices.first(where: { e.ovenPie($0) == nil }) {
            react(); gesture([c + noise(2), L0.slots[slot] + noise(2)])
            return true
        }
        return false
    }

    func play(seconds: Double) -> DayResult {
        let end = t + seconds
        var worst = 0.0
        var seen: [Int: Double] = [:]
        while e.phase == .playing && t < end {
            for c in e.waiting where seen[c.id] == nil { seen[c.id] = c.arrived }
            if !act() { step(dt: 1.0 / 60) }
            for c in e.customers { if case .leaving(true) = c.mood, let a = seen[c.id] { worst = max(worst, c.leftAt - a); seen[c.id] = nil } }
        }
        return DayResult(seconds: e.gameTime, score: e.score, served: e.served, threeStars: e.threeStars, burnt: e.burnt,
                         walkedOut: e.walkedOut, refused: e.refusedCount, cat: e.catMeals, worstWait: worst)
    }
}

print("\nfairness: a PERFECT player (quick fingers, 450 pt/s; plans around the oven) over many days, 8 minutes each (5.5 of them at full speed):")
for w in [988, 572] as [CGFloat] {
    var res: [DayResult] = []
    for s in 1...(w == 988 ? 24 : 16) { res.append(Session(seed: UInt64(300 + s), width: w, player: .perfect).play(seconds: 480)) }
    let mistakes = res.reduce(0) { $0 + $1.burnt + $1.walkedOut }
    let served = res.reduce(0) { $0 + $1.served }, three = res.reduce(0) { $0 + $1.threeStars }
    let worstWait = res.map { $0.worstWait }.max() ?? 0
    check("at \(Int(w)) pt: \(res.count) days of 8 min, not one burnt or walked out; every manousheh 3 stars",
          mistakes == 0 && res.allSatisfy { $0.seconds >= 479 } && three == served && served > 0,
          String(format: "(%d served, %d with 3 stars; the longest a served customer waited %.1f s of their %.0f)", served, three, worstWait, E.patience(at: 500)))
}

print("\ndifficulty: a HUMAN-LIKE player (220 pt/s, 300 +- 80 ms to react before every move, sweeps off by +-2.5 pt, an extra")
print("  pass now and then, takes each one out at a different moment between just golden and nearly toasty, forgets one in 25 for a few seconds):")
var humanMedian = 0.0
for (w, n) in [(988, 60), (572, 40)] as [(CGFloat, Int)] {
    var res: [DayResult] = []
    for s in 1...n { res.append(Session(seed: UInt64(900 + s), width: w, player: .human).play(seconds: 900)) }
    let lengths = res.map { $0.seconds }.sorted(), scores = res.map { $0.score }.sorted()
    func alive(_ s: Double) -> Double { Double(lengths.filter { $0 >= s }.count) / Double(lengths.count) * 100 }
    let burnt = res.reduce(0) { $0 + $1.burnt }, walked = res.reduce(0) { $0 + $1.walkedOut }
    let served = res.reduce(0) { $0 + $1.served }, three = res.reduce(0) { $0 + $1.threeStars }
    let median = lengths[lengths.count / 2]
    if w == 988 { humanMedian = median }
    print(String(format: "  %d pt: a day lasts %.0f s (median; %.0f-%.0f the middle half); still going at 2 min %.0f%%, 4 min %.0f%%, 6 min %.0f%%",
                 Int(w), median, lengths[lengths.count / 4], lengths[lengths.count * 3 / 4], alive(120), alive(240), alive(360)))
    print(String(format: "    ★ %d median (best %d); %.1f stars a manousheh, %.0f%% of them perfect; mistakes: %d burnt, %d walked out",
                 scores[scores.count / 2], scores.last!, Double(res.reduce(0) { $0 + $1.score }) / Double(max(1, served)), Double(three) / Double(max(1, served)) * 100, burnt, walked))
    if w == 988 {
        check("a human-like player gets going: nearly all last 2 minutes, and the day gets hard: few last 15 minutes",
              alive(120) >= 85 && alive(890) <= 50, String(format: "(%.0f%% at 2 min, %.0f%% at 15 min)", alive(120), alive(890)))
    }
}
struct Scene { let name: String; var extras: ManakishArt.Extras = .init(); let make: (CGFloat) -> E }
/// A day under way at t = 100 + `at` (the ramp `at` seconds in), nobody coming by themselves.
func day(_ w: CGFloat, at gt: Double = 30, best: Int = 0) -> E {
    let e = E(width: w, best: best)
    e.random = seeded(4)
    e.autoCustomers = false
    e.start(at: 100 - gt)
    e.advance(to: 100)
    return e
}
let scenes: [Scene] = [
    Scene(name: "title screen, first time") { w in E(width: w) },
    Scene(name: "title screen with a best day") { w in E(width: w, best: 46) },
    Scene(name: "the start: Yalla!, the first dough rolling down, the first customer walking in") { w in
        let e = E(width: w); e.random = seeded(9); e.start(at: 100); e.advance(to: 100.45); e.addCustomer(order: .zaatar, at: 99, look: 1); e.advance(to: 100.5); return e
    },
    Scene(name: "stretching: a finger drags across the dough (half flat), a hint, orders on the board", extras: .init(hints: [.stretch])) { w in
        let e = day(w)
        e.addCustomer(order: .zaatar, at: 70, look: 0); e.addCustomer(order: .nosNos, at: 90, look: 2)
        _ = e.debugSetStation(stretch: 0.45)
        e.begin(1, x: e.layout.stationX - 20, at: 100); e.move(1, x: e.layout.stationX + 6, at: 100.05)
        return e
    },
    Scene(name: "topping: the za'atar bowl tipped over the dough, half covered") { w in
        let e = day(w)
        e.addCustomer(order: .zaatar, at: 70, look: 0); e.addCustomer(order: .jebneh, at: 90, look: 5)
        _ = e.debugSetStation(stretch: 1)
        let c = e.layout.stationX, r = e.layout.pieD / 2
        e.begin(1, x: e.layout.bowlX[0], at: 100); e.move(1, x: c - r - 4, at: 100.1); e.move(1, x: c + 2, at: 100.2)
        return e
    },
    Scene(name: "a busy furn: raw, perfect (sparkle), toasty (smoke) in the oven; one on the pass; five orders, one cross", extras: .init(hints: [.out])) { w in
        let e = day(w, at: 60)
        for (i, (o, lk)) in [(E.Order.lahm, 7), (.zaatar, 2), (.kishk, 4), (.nosNos, 6), (.jebneh, 3)].enumerated() {
            e.addCustomer(order: o, at: 100 - 60 + Double(i) * 6 - (i == 0 ? 0 : 0), look: lk)
        }
        e.advance(to: 100)
        _ = e.debugSetStation(stretch: 1, cover: [.zaatar: full])
        e.debugPie(.oven(0), cover: [.lahm: full], bake: 0.15)
        if e.layout.slots.count > 2 {
            e.debugPie(.oven(1), cover: [.zaatar: halves(1.4, 0), .jebneh: halves(0, 1.3)], bake: 0.6)
            e.debugPie(.oven(2), cover: [.kishk: full], bake: 0.86)
        } else {
            e.debugPie(.oven(1), cover: [.zaatar: halves(1.4, 0), .jebneh: halves(0, 1.3)], bake: 0.6)
        }
        e.debugPie(.pass(0), cover: [.jebneh: full], bake: 0.64)
        e.advance(to: 100.4)
        return e
    },
    Scene(name: "the peel: a topped one rides into the oven") { w in
        let e = day(w)
        e.addCustomer(order: .jebneh, at: 80, look: 5)
        _ = e.debugSetStation(stretch: 1, cover: [.jebneh: full])
        let c = e.layout.stationX
        e.begin(1, x: c, at: 100); e.move(1, x: c + 40, at: 100.1); e.move(1, x: e.layout.slots[0] - 6, at: 100.2)
        return e
    },
    Scene(name: "out of the oven, golden, on its way to the customer who ordered it") { w in
        let e = day(w)
        e.addCustomer(order: .zaatar, at: 80, look: 6); e.addCustomer(order: .kishk, at: 85, look: 7)
        e.debugPie(.oven(0), cover: [.zaatar: full], bake: 0.55)
        e.advance(to: 100.3)
        e.begin(1, x: e.layout.slots[0], at: 100.3); e.move(1, x: e.layout.pass.midX, at: 100.4); e.move(1, x: e.layout.pass.maxX - 6, at: 100.5)
        return e
    },
    Scene(name: "served: ★★★ Sahtein!, she leaves with it in paper, the mug cheers") { w in
        let e = day(w)
        e.addCustomer(order: .zaatar, at: 80, look: 0); e.addCustomer(order: .lahm, at: 85, look: 1)
        e.debugPie(.pass(0), cover: [.zaatar: full], bake: 0.6)
        e.advance(to: 100.1)
        let x = e.layout.passSlots[0]
        e.begin(1, x: x, at: 100.1); e.move(1, x: e.layout.street.minX + 20, at: 100.3); e.end(1, x: e.layout.street.minX + 20, at: 100.35)
        e.advance(to: 100.75)
        return e
    },
    Scene(name: "raw: Ni2a! and it comes back to the pass") { w in
        let e = day(w)
        e.addCustomer(order: .jebneh, at: 80, look: 4)
        e.debugPie(.pass(0), cover: [.jebneh: full], bake: 0.2)
        e.advance(to: 100.1)
        e.begin(1, x: e.layout.passSlots[0], at: 100.1); e.move(1, x: e.layout.street.minX + 20, at: 100.3); e.end(1, x: e.layout.street.minX + 20, at: 100.35)
        e.advance(to: 100.6)
        return e
    },
    Scene(name: "burnt: Ya 7aram!, smoke, the first mistake on the plaque") { w in
        let e = day(w)
        e.addCustomer(order: .kishk, at: 80, look: 2)
        e.debugPie(.oven(0), cover: [.kishk: full], bake: 0.97)
        e.advance(to: 101.0)
        return e
    },
    Scene(name: "walked out: Yalla bye! (a mistake too)") { w in
        let e = day(w)
        e.addCustomer(order: .nosNos, at: 70, look: 4, patience: 100.5 - 70 - Double((e.layout.width + 12 - e.layout.queue[0]) / E.walkIn))
        e.addCustomer(order: .zaatar, at: 92, look: 5)
        e.advance(to: 100.9)
        return e
    },
    Scene(name: "nobody ordered it: the street cat takes it (miaw)") { w in
        let e = day(w)
        e.debugPie(.pass(0), cover: [.kishk: full, .zaatar: full], bake: 0.6, at: 82.2)
        e.advance(to: 100.9)
        return e
    },
    Scene(name: "every kind: half-half on the slab; lahm bi ajeen, kishk, za'atar, cheese baked") { w in
        let e = day(w)
        _ = e.debugSetStation(stretch: 1, cover: [.zaatar: halves(1.5, 0), .jebneh: halves(0, 1.4)])
        e.debugPie(.oven(0), cover: [.lahm: full], bake: 0.6)
        e.debugPie(.oven(1), cover: [.kishk: full], bake: 0.6)
        e.debugPie(.pass(0), cover: [.zaatar: full], bake: 0.6)
        e.debugPie(.pass(1), cover: [.jebneh: full], bake: 0.6)
        e.advance(to: 100.05)
        return e
    },
    Scene(name: "too much: a heap of za'atar in the middle, too little at the edges") { w in
        let e = day(w)
        _ = e.debugSetStation(stretch: 1, cover: [.zaatar: [0, 0.2, 0.5, 1.2, 2.6, 3.4, 3.6, 2.8, 1.4, 0.4, 0.1, 0]])
        return e
    },
    Scene(name: "paused: tap to carry on", extras: .init(carryOn: true)) { w in
        let e = day(w)
        e.addCustomer(order: .zaatar, at: 90, look: 3)
        e.debugPie(.oven(0), cover: [.zaatar: full], bake: 0.5)
        e.advance(to: 100.2)
        return e
    },
    Scene(name: "the end of the day (no new best)") { w in
        let e = day(w, best: 80)
        e.debugScore(34)
        e.debugEnd(at: 100)
        e.advance(to: 102.5)
        return e
    },
    Scene(name: "NEW BEST!") { w in
        let e = day(w, best: 20)
        e.debugScore(34)
        e.debugEnd(at: 100)
        e.advance(to: 101.3)
        return e
    },
]

func sheet(_ width: CGFloat, mag: CGFloat, name: String, x0: CGFloat = 0, cw: CGFloat? = nil) {
    let cw = cw ?? width
    let rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(cw * 2 * mag) + 40, Int(rowH * CGFloat(scenes.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in scenes.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.name, 20, y0 + H * 2 * mag + 6, size: 15)
        let img = render(s.make(width), width: width, extras: s.extras).cgImage!
        let crop = img.cropping(to: CGRect(x: x0 * 2, y: 0, width: cw * 2, height: H * 2))!
        g.cgContext.draw(crop, in: CGRect(x: 20, y: y0, width: cw * 2 * mag, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, name)
}

// ============================================================ 7. both hosts, the top edge, a frame's cost, full resolution
print("\nhosts and cost:")
/// Draws an engine the way ManakishView.draw does (flipping a bottom-up host itself).
final class Probe: NSView {
    let engine: E
    let extras: ManakishArt.Extras
    init(frame: NSRect, engine: E, extras: ManakishArt.Extras) { self.engine = engine; self.extras = extras; super.init(frame: frame) }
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
        ManakishArt.draw(engine, in: bounds, extras: extras)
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
do {
    var worst = 0.0, apart = 999.0
    for w in [988, 572] as [CGFloat] {
        for s in scenes {
            let probe = Probe(frame: NSRect(x: 0, y: 0, width: w, height: H), engine: s.make(w), extras: s.extras)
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
    let r = Rig(seed: 4); r.view.paused = false; r.tap(500); r.run(6)
    r.stretchAll()
    let d = meanDiff(viewPixels(r.view, flipped: false), viewPixels(r.view, flipped: true))
    check("the view itself, mid-day: identical on both hosts", d < 0.5, String(format: "(%.4f / 255)", d))
}
do {
    // the top edge: the people, the bowl lifted, the mug's hop and the words stay under the bar's top edge
    var top = CGFloat.infinity
    for s in scenes.dropFirst(2) {
        let e = s.make(988)
        let (rep, g) = newSheet(988 * 2, Int((H + 20) * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: 2, height: H + 20) {
            NSGraphicsContext.current!.cgContext.translateBy(x: 0, y: 20)
            ManakishArt.drawCustomers(e, t: e.displayTime)
            ManakishArt.drawBowls(e, t: e.displayTime, lifted: true)
            ManakishArt.drawMug(e, t: e.displayTime)
            for p in e.popups { ManakishArt.drawPopup(e, p, t: e.now) }
            for p in e.pies { ManakishArt.drawPie(e, p, at: e.displayTime) }
        }
        NSGraphicsContext.restoreGraphicsState()
        let data = rep.bitmapData!
        rows: for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 60 { top = min(top, CGFloat(y) / 2 - 20); break rows }
        }
    }
    check("the people, a lifted bowl, the mug's hop, the words: all under the bar's top edge", top >= 0, String(format: "(highest pixel %.1f pt from the top)", top))
}
do {
    // a frame's cost at a busy moment of a real day
    let sess = Session(seed: 3, width: 988, player: .perfect)
    _ = sess.play(seconds: 200)
    let e = sess.e
    _ = render(e, width: 988)
    let (_, ctx) = newSheet(988 * 2, Int(H * 2))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    var times: [Double] = []
    for k in 0..<200 {
        sess.step(dt: 1.0 / 60)
        let t0 = CFAbsoluteTimeGetCurrent()
        drawTopDown(ctx, origin: .zero, scale: 2, height: H) { ManakishArt.draw(e, in: NSRect(x: 0, y: 0, width: 988, height: H)) }
        times.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        _ = k
    }
    NSGraphicsContext.restoreGraphicsState()
    times.sort()
    let med = times[times.count / 2]
    print(String(format: "  into a 2x bitmap at 988 pt, 3 min into a busy day (%d manakish, %d customers): median %.2f ms, worst %.2f ms -> %.1f%% of a core at 60 fps",
                 e.pies.count, e.customers.count, med, times.last!, med * 60 / 10))
    check("a frame costs under 3 ms", med < 3, String(format: "(%.2f ms)", med))
    // the busiest moment staged: six manakish (three in the oven, smoke, a sparkle), five customers, five tickets, a hint
    let busy = scenes[5].make(988)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    func cost(cold: Bool) -> Double {
        var ts: [Double] = []
        for _ in 0..<120 {
            if cold { ManakishArt.forgetSprites() }
            let t0 = CFAbsoluteTimeGetCurrent()
            drawTopDown(ctx, origin: .zero, scale: 2, height: H) { ManakishArt.draw(busy, in: NSRect(x: 0, y: 0, width: 988, height: H), extras: scenes[5].extras) }
            ts.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        }
        ts.sort(); return ts[ts.count / 2]
    }
    let warm = cost(cold: false), cold = cost(cold: true)
    NSGraphicsContext.restoreGraphicsState()
    print(String(format: "  the busiest moment staged (6 manakish, 5 customers, 5 tickets): %.2f ms a frame; %.2f ms if every picture had to be made again (never all at once in play)", warm, cold))
    check("the busiest moment costs under 3 ms a frame (this harness is built without -O; the app is built with it)", warm < 3, String(format: "(%.2f ms)", warm))
    // the bar's way: the view in a layer-backed window, drawn by Core Animation
    let v = ManakishView()
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 988, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 988, height: 30))
    root.wantsLayer = true
    win.contentView = root
    v.frame = root.bounds
    root.addSubview(v)
    win.orderFrontRegardless()
    v.defaults = defaults
    v.log = { _ in }
    let bot = Session(seed: 3, width: 988, player: .perfect, engine: v.engine, at: 100)
    v.now = { bot.t }
    while bot.e.gameTime < 150 { if !bot.act() { bot.step(dt: 1.0 / 60) } }
    v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
    var lt: [Double] = []
    var frames = 0
    while frames < 90 {
        if !bot.act() { bot.step(dt: 1.0 / 60) }
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded()
        CATransaction.flush()
        lt.append((CACurrentMediaTime() - t0) * 1000)
        frames += 1
    }
    lt.sort()
    print(String(format: "  through a layer-backed window (the bar's way, %.0fx), mid-day: median %.2f ms, worst %.2f ms (%d frames drawn) -> %.1f%% of a core at 60 fps",
                 win.backingScaleFactor, lt[lt.count / 2], lt.last!, v.framesDrawn, lt[lt.count / 2] * 60 / 10))
    check("drawn by Core Animation in a window: median under 4 ms", lt[lt.count / 2] < 4 && v.framesDrawn >= 90)
    let bg = ManakishArt.background
    check("in the window the furn is kept at its pixels per point, and never under 2x",
          bg.map { $0.scale >= max(2, win.backingScaleFactor) && CGFloat($0.image.width) >= 988 * $0.scale - 1 } == true,
          "(window \(win.backingScaleFactor)x; \(bg.map { "\($0.image.width) x \($0.image.height) px" } ?? "none"))")
    win.orderOut(nil)
}

print("\nfull resolution (the furn and the street are one picture drawn once):")
do {
    func renderAt(_ e: E, width W: CGFloat, scale s: CGFloat) -> (NSBitmapImageRep, CGFloat) {
        let (rep, g) = newSheet(Int((W * s).rounded()), Int((H * s).rounded()))
        var reported: CGFloat = 0
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: s, height: H) {
            reported = abs(NSGraphicsContext.current!.cgContext.userSpaceToDeviceSpaceTransform.a)
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
            ManakishArt.draw(e, in: NSRect(x: 0, y: 0, width: W, height: H))
        }
        NSGraphicsContext.restoreGraphicsState()
        return (rep, reported)
    }
    let e = scenes[5].make(988)
    ManakishArt.forgetCache()
    let (_, oneX) = renderAt(e, width: 988, scale: 1)
    let b1 = ManakishArt.background
    check("through a context that reports 1x, the furn is still cached at 2 px per pt (1976 x 60 px for 988 x 30 pt)",
          oneX == 1 && b1.map { $0.scale == 2 && $0.image.width == 1976 && $0.image.height == 60 } == true,
          "(the context reports \(oneX)x; \(b1.map { "\($0.image.width) x \($0.image.height) px at \($0.scale)x" } ?? "none"))")
    ManakishArt.forgetCache()
    let v = ManakishView()
    v.defaults = defaults; v.log = { _ in }
    v.now = { 3000 }; v.paused = false
    let (_, vg) = newSheet(988, 30)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = vg
    drawTopDown(vg, origin: .zero, scale: 1, height: H) { v.draw(v.bounds) }
    NSGraphicsContext.restoreGraphicsState()
    check("...and so through the view itself, outside any window, in a 1x context", ManakishArt.background.map { $0.scale == 2 && $0.image.width == 1976 } == true)
    v.paused = true
    check("the scale: max(2, the window's, the context's), in steps of 0.5",
          ManakishArt.tileScale(backing: nil, context: nil) == 2 && ManakishArt.tileScale(backing: 1, context: nil) == 2
          && ManakishArt.tileScale(backing: 3, context: nil) == 3 && ManakishArt.tileScale(backing: 2.2, context: nil) == 2.5)
    // the picture is the vectors: at 2x a frame from the cache and one drawn all in vectors match
    var worst = 0.0
    for s in [scenes[3], scenes[5], scenes[8]] {
        let en = s.make(988)
        ManakishArt.forgetCache()
        _ = renderAt(en, width: 988, scale: 1)                       // cached through the 1x context
        let (cached, _) = renderAt(en, width: 988, scale: 2)
        ManakishArt.drawsFromCache = false
        let (vector, _) = renderAt(en, width: 988, scale: 2)
        ManakishArt.drawsFromCache = true
        worst = max(worst, meanDiff(cached, vector))
    }
    check("at 2x, a frame from the cached furn and pictures (manakish, people, tickets, bowls) matches the same frame drawn all in vectors",
          worst < 0.3, String(format: "(worst mean difference %.4f / 255)", worst))
    // the pictures of things, made through a 1x context, are 2x too
    ManakishArt.forgetSprites()
    _ = renderAt(scenes[5].make(988), width: 988, scale: 1)
    let sp = ManakishArt.sprites.values
    check("through a 1x context every picture of a thing (a manousheh, a person, a ticket, a bowl) is made at 2 px per pt",
          !sp.isEmpty && sp.allSatisfy { $0.scale == 2 && CGFloat($0.image.width) >= $0.rect.width * 2 && CGFloat($0.image.height) >= $0.rect.height * 2 },
          "(\(sp.count) pictures, e.g. \(sp.first.map { "\(Int($0.rect.width)) x \(Int($0.rect.height)) pt -> \($0.image.width) x \($0.image.height) px" } ?? "-"))")
    // and they stay few over a long day drawn at 60 fps
    ManakishArt.forgetSprites()
    let made0 = ManakishArt.spritesMade
    let long = Session(seed: 77, width: 988, player: .human)
    var most = 0, frames = 0
    long.each = { e in
        frames += 1
        if frames % 2 == 0 { _ = render(e, width: 988); most = max(most, ManakishArt.sprites.count) }
    }
    _ = long.play(seconds: 240)
    let made = ManakishArt.spritesMade - made0
    check("over a 4-minute day drawn at 30 fps, the pictures kept never pass 240 (\(most) at most); \(made) made, about \(made * 30 / max(1, frames / 2)) a second",
          most <= ManakishArt.spriteLimit && made > 0)
    ManakishArt.forgetSprites()
    ManakishArt.forgetCache()
}

// ============================================================ 8. stills at real size
sheet(988, mag: 1, name: outPath)
sheet(572, mag: 1, name: path("572"))
sheet(988, mag: 3, name: path("left"), x0: 0, cw: 340)
sheet(988, mag: 3, name: path("mid"), x0: 320, cw: 340)
sheet(988, mag: 3, name: path("right"), x0: 648, cw: 340)
// the cast: every neighbour, every face, real size (2x) magnified 6x
do {
    let faces: [(String, ManakishArt.Face, ManakishArt.Arms, CGFloat)] = [("waiting", .waiting, .down, -1), ("happy", .happy, .down, -1),
        ("impatient", .impatient, .crossed, -1), ("cross", .cross, .crossed, -1), ("talking", .talking, .down, -1), ("served", .delighted, .holding, 1)]
    let cellW: CGFloat = 22, zoom: CGFloat = 6
    let (rep, g) = newSheet(Int(cellW * 2 * zoom * CGFloat(faces.count)) + 40, Int(H * 2 * zoom * 8) + 200)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for lk in 0..<8 {
        for (i, f) in faces.enumerated() {
            let (cell, cg) = newSheet(Int(cellW * 2), Int(H * 2))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
            drawTopDown(cg, origin: .zero, scale: 2, height: H) {
                ManakishArt.rgb(0.62, 0.66, 0.78).setFill(); NSRect(x: 0, y: 0, width: cellW, height: H).fill()
                ManakishArt.drawPerson(ManakishArt.Person(look: lk, x: cellW / 2, facing: f.3, face: f.1, arms: f.2,
                                                          parcel: f.2 == .holding ? ManakishArt.toppingColors(.zaatar).wash : nil))
            }
            NSGraphicsContext.restoreGraphicsState()
            let y0 = CGFloat(rep.pixelsHigh) - CGFloat(lk + 1) * (H * 2 * zoom + 22)
            g.cgContext.draw(cell.cgImage!, in: CGRect(x: 20 + CGFloat(i) * cellW * 2 * zoom, y: y0, width: cellW * 2 * zoom, height: H * 2 * zoom))
            if lk == 0 { label(f.0, 24 + CGFloat(i) * cellW * 2 * zoom, CGFloat(rep.pixelsHigh) - 18, size: 15) }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("cast"))
}
// the manakish: every kind as it bakes, real size magnified 6x
do {
    let kinds: [(String, [E.Topping: [Double]])] = [("za'atar", [.zaatar: full]), ("cheese", [.jebneh: full]), ("half-half", [.zaatar: halves(1.5, 0), .jebneh: halves(0, 1.4)]),
                                                     ("lahm bi ajeen", [.lahm: full]), ("kishk", [.kishk: full]), ("too much", [.zaatar: [0, 0.3, 0.8, 1.6, 2.8, 3.4, 3.6, 2.6, 1.2, 0.5, 0.1, 0]])]
    let bakes: [Double] = [0, 0.45, 0.6, 0.86, 1.0]
    let l = L(width: 988)
    let cellW = l.pieD + 8, zoom: CGFloat = 6, cellH: CGFloat = 16
    let (rep, g) = newSheet(Int(cellW * 2 * zoom * CGFloat(bakes.count)) + 40, Int((cellH * 2 * zoom + 22) * CGFloat(kinds.count)) + 30)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (k, kind) in kinds.enumerated() {
        for (i, b) in bakes.enumerated() {
            let (cell, cg) = newSheet(Int(cellW * 2), Int(cellH * 2))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
            drawTopDown(cg, origin: .zero, scale: 2, height: cellH) {
                ManakishArt.marbleLow.setFill(); NSRect(x: 0, y: 0, width: cellW, height: cellH).fill()
                var p = E.Pie(id: 3 + k, place: .station, placedAt: 0)
                p.stretch = 1
                for (t, v) in kind.1 { p.cover[t.rawValue] = v }
                NSGraphicsContext.current!.cgContext.translateBy(x: 0, y: -L.pieY + cellH / 2)
                ManakishArt.drawDough(p, x: cellW / 2, y: L.pieY, D: l.pieD, H: l.pieH, width: l.pieD, bake: b, t: 0, inOven: false)
            }
            NSGraphicsContext.restoreGraphicsState()
            let y0 = CGFloat(rep.pixelsHigh) - 30 - CGFloat(k + 1) * (cellH * 2 * zoom + 22)
            g.cgContext.draw(cell.cgImage!, in: CGRect(x: 20 + CGFloat(i) * cellW * 2 * zoom, y: y0, width: cellW * 2 * zoom, height: cellH * 2 * zoom))
            label("\(kind.0), bake \(b)", 24 + CGFloat(i) * cellW * 2 * zoom, y0 + cellH * 2 * zoom + 4, size: 14)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("manakish"))
}

// ============================================================ 9. a bot's day as a GIF (the human-like player)
do {
    var chosen: UInt64 = 1
    for s in 1...80 {
        let r = Session(seed: UInt64(2000 + s), width: 988, player: .human).play(seconds: 400)
        if r.served >= 12 && r.burnt >= 1 && r.seconds < 400 { chosen = UInt64(2000 + s); break }
    }
    let fps = 12.0
    var frames: [CGImage] = []
    var next = 0.0
    let sess = Session(seed: chosen, width: 988, player: .human)
    let total = Session(seed: chosen, width: 988, player: .human).play(seconds: 400).seconds
    sess.each = { e in
        let gt = e.gameTime
        if gt >= next && (gt < 40 || gt > total - 25) { frames.append(render(e, width: 988, extras: .init(hints: Set(ManakishHint.allCases))).cgImage!); next = gt + 1 / fps }
    }
    let res = sess.play(seconds: 400)
    let e = sess.e
    var t = e.now
    if e.phase == .over { for _ in 0..<Int(3.5 * fps) { t += 1 / fps; e.advance(to: t); frames.append(render(e, width: 988).cgImage!) } }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("day", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print(String(format: "\nGIF: day #%d, %.0f s (its first 40 s and last 25 s), ★ %d, %d served, %d burnt, %d walked out; %d frames at %.0f fps",
                 chosen, res.seconds, res.score, res.served, res.burnt, res.walkedOut, frames.count, fps))
}

// ============================================================ 10. finer than 2x, LAST (a 3x context)
do {
    ManakishArt.forgetCache()
    let (rep, g) = newSheet(988 * 3, 90)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: 3, height: H) { ManakishArt.draw(E(width: 988), in: NSRect(x: 0, y: 0, width: 988, height: H)) }
    NSGraphicsContext.restoreGraphicsState()
    _ = rep
    check("in a 3x context the furn is cached at 3 px per pt", ManakishArt.background.map { $0.scale == 3 && $0.image.width == 2964 } == true)
    ManakishArt.forgetCache()
}

defaults.removePersistentDomain(forName: suite)
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
      + "\nwrote \(outPath), -572.png, -left/-mid/-right.png, -cast.png, -manakish.png and -day.gif")
if failures > 0 { exit(1) }
