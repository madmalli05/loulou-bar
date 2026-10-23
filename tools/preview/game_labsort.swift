import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// Lab Sort, proved offscreen: the pour rule, the game (undo, restart, corks, the win, progress kept), that the
// generator NEVER deals an unsolvable level (levels 1-20, many seeds, every solution replayed by the game's own rule),
// what a tap at x hits at every width, that the clock runs at 60 fps and only while something moves (nothing ticks
// while she thinks), both hosts, a frame's cost at 60 fps in a 2x bitmap and through a layer-backed window, stills at
// real size and a GIF of the solver playing a level.
//
//   bash tools/preview.sh game_labsort <out.png>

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
func seeded(_ seed: UInt64) -> () -> CGFloat {
    var s = seed &* 2862933555777941757 &+ 3037000493
    return { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(s >> 11) / Double(1 << 53)) }
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }
let H = LabSortLayout.height

// Progress goes to throwaway preference suites, never to the app's own (and never to ~/Library/Logs).
var suites: [String] = []
func freshDefaults(_ name: String) -> UserDefaults {
    let s = "ca.loulou.labsort-preview.\(name)"
    suites.append(s)
    let d = UserDefaults(suiteName: s)!
    d.removePersistentDomain(forName: s)
    return d
}

/// A LabSortView on a virtual clock, its haptics, exits, taps and log lines recorded.
final class Rig {
    var clock: CFTimeInterval = 1000
    let view: LabSortView
    var logs: [String] = []
    var haptics: [(at: Double, firm: Bool)] = []
    var exits = 0, touches = 0
    let defaults: UserDefaults

    init(width: CGFloat = LabSortView.preferredWidth, defaults d: UserDefaults, seed: UInt64 = 7) {
        defaults = d
        view = LabSortView(defaults: d, log: { _ in })
        view.engine.log = { [unowned self] in self.logs.append($0) }
        view.frame = NSRect(x: 0, y: 0, width: width, height: H)
        view.now = { [unowned self] in self.clock }
        view.random = seeded(seed)
        view.onHaptic = { [unowned self] f in self.haptics.append((self.clock, f)) }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.paused = false
    }
    var engine: LabSortEngine { view.engine }
    func tap(_ x: CGFloat) { view.tap(atX: x) }
    func tapTube(_ i: Int) { view.tap(atX: view.layout.centre(i)) }
    /// Runs the clock the way the real timer would: a tick every 1/fps s while the view's clock runs. Returns the ticks.
    @discardableResult func run(_ seconds: Double, fps: Double = 60) -> Int {
        var n = 0
        let end = clock + seconds
        while clock < end - 1e-9 {
            clock += 1 / fps
            if view.isTicking { view.tick(); n += 1 }
        }
        return n
    }
    @discardableResult func runUntilIdle(limit: Double = 20) -> Int {
        var n = 0, t = 0.0
        while view.isTicking && t < limit { clock += 1.0 / 60; t += 1.0 / 60; view.tick(); n += 1 }
        return n
    }
}

func viewPixels(_ v: NSView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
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

// ============================================================ 1. the pour rule
print("the pour rule:")
do {
    typealias R = LabSortRules
    check("into an empty tube: the whole top run goes", R.pourAmount(from: [0, 1, 1], to: []) == 2)
    check("onto the same colour: every layer of it that sits together", R.pourAmount(from: [0, 2, 2, 2], to: [2]) == 3)
    check("partial: only as much as fits (3 on top, room for 2)", R.pourAmount(from: [0, 1, 1, 1], to: [3, 1]) == 2)
    check("onto another colour: no", R.pourAmount(from: [0, 1], to: [1, 0]) == 0)
    check("into a full tube: no", R.pourAmount(from: [1], to: [0, 0, 1, 1]) == 0)
    check("from an empty tube: no", R.pourAmount(from: [], to: [1]) == 0)
    check("from a corked tube (full of one colour): no", R.pourAmount(from: [3, 3, 3, 3], to: []) == 0)
    check("a full but mixed tube may pour", R.pourAmount(from: [3, 3, 2, 3], to: []) == 1)
    check("complete = 4 of one colour", R.isComplete([1, 1, 1, 1]) && !R.isComplete([1, 1, 1]) && !R.isComplete([1, 1, 2, 1]))
    check("solved = every tube empty or complete", R.isSolved([[0, 0, 0, 0], [], [1, 1, 1, 1]]) && !R.isSolved([[0, 0, 0], [0], [1, 1, 1, 1]]))
    check("a saved rack is checked before it is trusted", R.isValid([[0, 1, 0, 1], [1, 0, 1, 0], []], palette: 10)
          && !R.isValid([[0, 1, 0], [1, 0, 1, 0], []], palette: 10) && !R.isValid([[0, 0, 0, 0, 0], [], []], palette: 10)
          && !R.isValid([[12, 12, 12, 12], []], palette: 10))
}

// ============================================================ 2. the game
print("\nthe game (taps on tubes, undo, restart, corks, the win, progress):")
do {
    var logs: [String] = []
    let d = freshDefaults("engine")
    let e = LabSortEngine(defaults: d, log: { logs.append($0) })
    check("a first launch starts at level 1, on the title", e.level == 1 && e.phase == .title && !e.hasRackInProgress)
    e.play(rack: [[0, 1, 0, 1], [1, 0, 1, 0], [], []], level: 3)
    check("tap a tube: it is lifted", e.tap(tube: 0) == .picked(0) && e.selected == 0)
    check("tap it again: put down", e.tap(tube: 0) == .putDown(0) && e.selected == nil)
    check("an empty tube cannot be lifted (it shakes)", e.tap(tube: 2) == .refused(2) && e.selected == nil)
    _ = e.tap(tube: 0)
    check("pour onto another colour: refused, the target shakes, the tube stays lifted", e.tap(tube: 1) == .refused(1) && e.selected == 0 && e.moves == 0)
    if case .poured(let p) = e.tap(tube: 2) {
        check("pour into an empty tube", p.amount == 1 && e.tubes[0] == [0, 1, 0] && e.tubes[2] == [1] && e.moves == 1 && e.selected == nil)
    } else { check("pour into an empty tube", false) }
    _ = e.tap(tube: 1)
    if case .poured(let p) = e.tap(tube: 0) {
        check("pour onto the same colour", p.amount == 1 && e.tubes[0] == [0, 1, 0, 0] && e.tubes[1] == [1, 0, 1] && e.moves == 2)
    } else { check("pour onto the same colour", false) }
    check("undo: one step back", e.undo() && e.tubes[0] == [0, 1, 0] && e.tubes[1] == [1, 0, 1, 0] && e.moves == 1)
    check("...only one step", !e.undo() && e.moves == 1)
    _ = e.tap(tube: 1); _ = e.tap(tube: 0)
    let before = e.tubes
    e.restart()
    check("restart: the level from the start, no moves", e.tubes == e.startTubes && e.moves == 0 && e.startTubes == [[0, 1, 0, 1], [1, 0, 1, 0], [], []])
    check("undo after a restart brings the rack back", e.undo() && e.tubes == before && e.moves == 2)

    // a partial pour: three of a colour on top, room for one
    e.play(rack: [[1, 0, 0, 0], [1, 1, 0], [1], []], level: 3)
    _ = e.tap(tube: 0)
    if case .poured(let p) = e.tap(tube: 1) {
        check("a partial pour moves only what fits (3 on top, room for 1)", p.amount == 1 && e.tubes[0] == [1, 0, 0] && e.tubes[1] == [1, 1, 0, 0])
    } else { check("a partial pour moves only what fits (3 on top, room for 1)", false) }

    // corks and the win
    e.play(rack: [[0, 0, 0], [1, 1, 1, 1], [0], []], level: 4)
    check("a corked tube cannot be lifted", e.tap(tube: 1) == .refused(1))
    _ = e.tap(tube: 2)
    logs.removeAll()
    if case .poured(let p) = e.tap(tube: 0) {
        check("the last pour corks a tube and solves the level", p.completes && p.solves && e.phase == .solved)
    } else { check("the last pour corks a tube and solves the level", false) }
    check("solving: the next level is saved, one more solved, the best kept", d.integer(forKey: LabSortEngine.levelKey) == 5
          && d.integer(forKey: LabSortEngine.solvedKey) == 1 && e.best[4] == 1 && e.result?.level == 4 && e.result?.previousBest == nil)
    check("the log says so, once", logs == ["labsort: level 4 solved in 1 move (first time)"], "\(logs)")
    check("taps on tubes do nothing on the solved screen", e.tap(tube: 0) == .none)

    // the same level again, in more moves: the best stays
    e.play(rack: [[0, 0, 0], [1, 1, 1, 1], [0], []], level: 4)
    _ = e.tap(tube: 2); _ = e.tap(tube: 3); _ = e.tap(tube: 3); _ = e.tap(tube: 0)
    check("a slower solve keeps the best", e.phase == .solved && e.best[4] == 1 && e.result?.previousBest == 1 && e.result?.moves == 2)

    // progress across launches: a rack in progress is resumed, exactly
    let d2 = freshDefaults("resume")
    var logs2: [String] = []
    let a = LabSortEngine(defaults: d2, log: { logs2.append($0) })
    a.maxTubes = 12
    a.begin()
    let level1 = a.tubes
    let sol = LabSortSolver.solve(level1).moves ?? []
    for m in sol.prefix(3) { _ = a.tap(tube: m.from); _ = a.tap(tube: m.to) }
    let mid = a.tubes, midMoves = a.moves
    a.toTitle()
    let b = LabSortEngine(defaults: d2, log: { logs2.append($0) })
    check("a new launch: the title offers to continue", b.phase == .title && b.hasRackInProgress && b.level == 1)
    b.begin()
    check("...and picks up the rack exactly where she left it", b.tubes == mid && b.moves == midMoves && b.startTubes == level1)
    b.restart()
    check("...with the same level to restart from", b.tubes == level1)
    for m in sol { _ = b.tap(tube: m.from); _ = b.tap(tube: m.to) }
    check("solving it moves her on to level 2, the rack forgotten", b.phase == .solved && d2.integer(forKey: LabSortEngine.levelKey) == 2 && !b.hasRackInProgress)
    let c = LabSortEngine(defaults: d2, log: { logs2.append($0) })
    c.maxTubes = 12
    c.begin()
    check("the next launch starts level 2 fresh", c.level == 2 && c.moves == 0 && c.tubes == LabSortLevels.make(level: 2, maxTubes: 12).tubes)
    check("level starts and solves are logged, nothing per tap", logs2.filter { !$0.contains("start") && !$0.contains("resumed") && !$0.contains("solved") && !$0.contains("left") && !$0.contains("restarted") }.isEmpty,
          "(\(logs2.count) lines: \(logs2.map { String($0.prefix(40)) }.joined(separator: " | ")))")
    // a corrupted save is ignored, not trusted
    d2.set(Data("{\"level\":2,\"start\":[[0,0]],\"tubes\":[[0,0]],\"moves\":3}".utf8), forKey: LabSortEngine.boardKey)
    let bad = LabSortEngine(defaults: d2, log: { _ in })
    check("a saved rack that is not a valid rack is ignored", !bad.hasRackInProgress)
}

// ============================================================ 3. the levels: always solvable
print("\nthe generator (every level proved solvable by the solver, and the solution replayed by the game's own rule):")
var genWorstMs = 0.0, genTotalMs = 0.0, genCount = 0
do {
    var bad: [String] = []
    var attempts: [Int: Int] = [:]
    var scrambled = 0
    var worstNodes = 0
    var longest = 0
    for (maxTubes, salts) in [(12, 120), (11, 60), (7, 20)] {
        for level in 1...20 {
            for salt in 0..<salts {
                let t0 = CFAbsoluteTimeGetCurrent()
                let lv = LabSortLevels.make(level: level, maxTubes: maxTubes, salt: LabSortLevels.salt &+ UInt64(salt) &* 7919)
                let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
                genWorstMs = max(genWorstMs, ms); genTotalMs += ms; genCount += 1
                let n = LabSortLevels.colours(forLevel: level, maxTubes: maxTubes)
                attempts[lv.attempts, default: 0] += 1
                if lv.scrambled { scrambled += 1 }
                longest = max(longest, lv.solution.count)
                let ok = lv.colours == n && lv.tubes.count == n + LabSortLevels.empties
                    && LabSortRules.isValid(lv.tubes, palette: LabSortArt.reagents.count) && LabSortLevels.acceptable(lv.tubes)
                    && LabSortSolver.replay(lv.solution, on: lv.tubes).map(LabSortRules.isSolved) == true
                if !ok && bad.count < 3 { bad.append("level \(level) salt \(salt) at \(maxTubes) tubes") }
            }
        }
    }
    check("\(genCount) levels (1-20, three bar widths): all valid, mixed, and solved by replaying their solution", bad.isEmpty, bad.joined(separator: "; "))
    check("no level needed the fallback", scrambled == 0, "(\(scrambled) built by un-pouring)")
    let firstTry = attempts[1, default: 0]
    print(String(format: "  deals needed: %d%% first try, worst %d; longest solution %d pours; generating a level: %.1f ms on average, %.1f ms at worst",
                 Int(Double(firstTry) / Double(genCount) * 100), attempts.keys.max() ?? 0, longest, genTotalMs / Double(genCount), genWorstMs))
    check("making a level never stalls the bar (under 120 ms even at worst)", genWorstMs < 120, String(format: "(%.1f ms)", genWorstMs))
    _ = worstNodes

    // the colour ramp, and how it fits the bar
    let ramp = (1...22).map { LabSortLevels.colours(forLevel: $0, maxTubes: 12) }
    print("  colours per level (988 pt): \(ramp.map(String.init).joined(separator: " "))")
    check("level 1 has 3 colours and 2 empty tubes", LabSortLevels.make(level: 1, maxTubes: 12).tubes.count == 5 && ramp[0] == 3)
    check("the colours never go down, and top out at the palette (10)", zip(ramp, ramp.dropFirst()).allSatisfy { $0 <= $1 } && ramp.max() == 10)
    check("level N is the same puzzle every time", LabSortLevels.make(level: 9, maxTubes: 12).tubes == LabSortLevels.make(level: 9, maxTubes: 12).tubes)
    check("...and different levels are different puzzles", LabSortLevels.make(level: 9, maxTubes: 12).tubes != LabSortLevels.make(level: 10, maxTubes: 12).tubes)

    // the fallback really is solvable by construction
    var fallbackOK = true
    for n in 3...10 {
        for s in 0..<12 {
            var rng = LabSortRNG(seed: UInt64(n * 1000 + s))
            let pick = LabSortLevels.palette(n, rng: &rng)
            let built = LabSortLevels.scramble(pick, rng: &rng)
            let replayed = LabSortSolver.replay(built.solution, on: built.tubes)
            if !(LabSortRules.isValid(built.tubes, palette: 10) && replayed.map(LabSortRules.isSolved) == true) { fallbackOK = false }
        }
    }
    check("the fallback (built backwards from the sorted rack) always replays to solved", fallbackOK)
}

print("\nthe solver:")
do {
    let stuck = LabSortSolver.solve([[0, 1, 0, 1], [1, 0, 1, 0]])
    if case .unsolvable = stuck { check("a rack with no legal pour at all: unsolvable", true) } else { check("a rack with no legal pour at all: unsolvable", false) }
    // its pruning loses nothing: on small racks (3 colours, ONE spare tube, where dead ends are common) its verdict must
    // match a plain breadth-first search over every legal pour, with no pruning at all
    func bruteSolvable(_ start: [[Int]]) -> Bool {
        var seen: Set<[[Int]]> = [start]
        var queue = [start], qi = 0
        while qi < queue.count {
            let s = queue[qi]; qi += 1
            if LabSortRules.isSolved(s) { return true }
            for i in s.indices {
                for j in s.indices where i != j {
                    let n = LabSortRules.pourAmount(from: s[i], to: s[j])
                    guard n > 0, let c = s[i].last else { continue }
                    var x = s
                    x[i].removeLast(n)
                    x[j] += Array(repeating: c, count: n)
                    if seen.insert(x).inserted { queue.append(x) }
                }
            }
        }
        return false
    }
    var dead = 0, alive = 0, disagree = 0, badReplay = 0
    for s in 0..<150 {
        var rng = LabSortRNG(seed: UInt64(77 + s))
        var u = [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2]
        rng.shuffle(&u)
        let rack = [Array(u[0..<4]), Array(u[4..<8]), Array(u[8..<12]), []]
        if rack.contains(where: LabSortRules.isComplete) { continue }
        let brute = bruteSolvable(rack)
        switch LabSortSolver.solve(rack, maxNodes: 1_000_000) {
        case .unsolvable: dead += 1; if brute { disagree += 1 }
        case .solved(let m, _):
            alive += 1
            if !brute { disagree += 1 }
            if LabSortSolver.replay(m, on: rack).map(LabSortRules.isSolved) != true { badReplay += 1 }
        case .gaveUp: disagree += 1
        }
    }
    check("it agrees with an unpruned search on \(dead + alive) small racks, dead ends included", disagree == 0 && badReplay == 0 && dead > 0 && alive > 0,
          "(\(alive) solvable, \(dead) not; \(disagree) disagreements, \(badReplay) bad solutions)")
    // how hard the generated levels are for it
    var nodes: [Int] = [], lengths: [Int] = []
    var worstMs = 0.0
    for level in [5, 10, 15, 19, 20] {
        for salt in 0..<10 {
            let lv = LabSortLevels.make(level: level, maxTubes: 12, salt: UInt64(salt) &* 31337)
            let t0 = CFAbsoluteTimeGetCurrent()
            let v = LabSortSolver.solve(lv.tubes)
            worstMs = max(worstMs, (CFAbsoluteTimeGetCurrent() - t0) * 1000)
            nodes.append(v.nodes); lengths.append(v.moves?.count ?? -1)
        }
    }
    nodes.sort(); lengths.sort()
    print(String(format: "  levels 5-20: positions looked at: median %d, worst %d; solution %d-%d pours; worst %.1f ms",
                 nodes[nodes.count / 2], nodes.last!, lengths.first!, lengths.last!, worstMs))
    check("it solves every one of them", !lengths.contains(-1))
}

// ============================================================ 4. what a tap at x hits, at every width
print("\ntaps along the bar (the first 28 pt are back; undo and restart at the right end):")
do {
    var problems: [String] = []
    for w in [572, 600, 640, 724, 800, 900, 988, 1000] as [CGFloat] {
        let maxT = LabSortLayout.maxTubes(width: w)
        let biggest = min(maxT, LabSortLevels.colours(forLevel: 99, maxTubes: maxT) + LabSortLevels.empties)
        for n in Set([5, 8, biggest]).sorted() where n <= biggest {
            let L = LabSortLayout(width: w, count: n)
            func fail(_ s: String) { if problems.count < 6 { problems.append("\(Int(w)) pt, \(n) tubes: \(s)") } }
            if L.pitch < LabSortLayout.minPitch - 0.01 { fail("pitch \(L.pitch)") }
            for i in 0..<n {
                let c = L.centre(i)
                for dx in [0, -(L.pitch / 2 - 0.6), L.pitch / 2 - 0.6] as [CGFloat] where L.hit(c + dx) != .tube(i) { fail("x \(c + dx) misses tube \(i)") }
            }
            let left = L.centre(0) - L.tubeWidth / 2 - 7, right = L.centre(n - 1) + L.tubeWidth / 2 + 7
            if left < L.areaMinX - 0.01 || right > L.areaMaxX + 0.01 { fail("rack \(left)-\(right) outside \(L.areaMinX)-\(L.areaMaxX)") }
            for x in stride(from: 0, to: 28, by: 1.0) where L.hit(CGFloat(x)) != .back { fail("x \(x) is not back") }
            if L.hit(w - 15) != .restart || L.hit(w - 45) != .undo || L.hit(w - 0.5) != .restart { fail("controls") }
            if L.hit(L.areaMinX - 10) != .none { fail("the level label is not a tube") }
        }
        let L = LabSortLayout(width: w, count: biggest)
        print(String(format: "  %4.0f pt: up to %2d tubes (%d colours), %.1f pt apart (%.1f mm), tubes %.1f pt wide, rack %.0f-%.0f",
                     w, biggest, biggest - 2, L.pitch, L.pitch * 0.25, L.tubeWidth, L.rackMinX, L.rackMaxX))
    }
    check("every tube's whole share of the bar maps to it, at 8 widths from 572 to 1000 pt", problems.isEmpty, problems.joined(separator: "; "))
    check("the most tubes still leave a fingertip each (>= 36 pt)", LabSortLayout(width: 572, count: LabSortLayout.maxTubes(width: 572)).pitch >= 36)

    // through the view
    let r = Rig(width: 572, defaults: freshDefaults("taps"))
    r.tap(300)
    check("title: a tap anywhere starts", r.engine.phase == .playing && r.engine.level == 1)
    r.tap(10)
    check("back: onExit, and the title again", r.exits == 1 && r.engine.phase == .title)
    r.tap(500); r.runUntilIdle()
    check("...where a tap continues the same rack", r.engine.phase == .playing && r.engine.moves == 0)
    let L = r.view.layout
    r.tap(L.centre(0) + L.pitch / 2 - 1)
    check("a tap near a tube's edge lifts that tube", r.engine.selected == 0)
    r.tap(L.areaMinX - 20)
    check("a tap beside the rack puts it down", r.engine.selected == nil)
    check("every tap is reported (onTouch)", r.touches == 5, "(\(r.touches))")

    // the app may widen the view right after it appears (572 -> ~988 pt): taps and drawing follow the bounds
    let wv = Rig(width: 572, defaults: freshDefaults("widen"))
    wv.tap(300)
    wv.view.frame = NSRect(x: 0, y: 0, width: 988, height: H)
    wv.tap(LabSortLayout(width: 988, count: wv.engine.tubes.count).centre(2))
    check("widened from 572 to 988 pt after it appeared: taps follow the new bounds", wv.engine.selected == 2 && wv.view.layout.width == 988)
    let f0 = wv.view.framesDrawn
    _ = viewPixels(wv.view)
    check("framesDrawn counts every draw", wv.view.framesDrawn == f0 + 1)
}

// ============================================================ 5. the clock: only while something moves
print("\nthe clock (60 fps only while something moves; nothing while she thinks):")
var celebrationFrames = 0
do {
    let built = LabSortView()
    check("LabSortView() (the app's way) is wired to take her taps", tapViewWiringProblem(built) == nil && gameWiringProblem(built) == nil,
          tapViewWiringProblem(built) ?? "")
    let r = Rig(defaults: freshDefaults("clock"))
    check("title screen: no clock", !r.view.isTicking && r.run(60) == 0)
    r.engine.maxTubes = 12
    r.tap(500)
    check("a level on screen, untouched for a minute: no clock, no ticks", !r.view.isTicking && r.run(60) == 0)
    let lv = r.engine.tubes
    let sol = LabSortSolver.solve(lv).moves!
    r.haptics.removeAll()
    r.tapTube(sol[0].from)
    check("lifting a tube starts the clock at 60 fps", r.view.isTicking && r.view.frameInterval.map { abs($0 - 1.0 / 60) < 1e-9 } == true,
          "(\(r.view.frameInterval.map { String(format: "every %.4f s", $0) } ?? "no clock"))")
    let liftTicks = r.runUntilIdle()
    check("lifting a tube: a few frames, then the clock stops", liftTicks > 3 && liftTicks < 12 && !r.view.isTicking, "(\(liftTicks) ticks)")
    check("...with a light haptic", r.haptics.count == 1 && r.haptics[0].firm == false)
    r.tapTube(sol[0].to)
    let pm = r.view.motion.pours.last!
    let busyEnd = max(pm.end, pm.pour.completes ? pm.flowEnd + LabSortMotion.corkTime + LabSortMotion.sparkleTime : 0)
    let expect = Int(((busyEnd - pm.start) * 60).rounded(.up))
    let pourTicks = r.runUntilIdle()
    check("a pour: frames for exactly as long as it moves (out, pour, back), then the clock stops",
          abs(pourTicks - expect) <= 1 && pourTicks <= 40 && !r.view.isTicking,
          String(format: "(%d ticks = %.2f s)", pourTicks, Double(pourTicks) / 60))
    check("...a light haptic for the pour", r.haptics.count == 2 && r.haptics[1].firm == false)
    check("then a minute of thinking: no ticks at all", r.run(60) == 0)
    // a refused pour shakes
    r.tapTube(sol[1].from)
    r.runUntilIdle()
    let target = (0..<lv.count).first { j in j != sol[1].from && LabSortRules.pourAmount(from: r.engine.tubes[sol[1].from], to: r.engine.tubes[j]) == 0 && !r.engine.tubes[j].isEmpty }
    if let j = target {
        r.tapTube(j)
        let shakeTicks = r.runUntilIdle()
        check("an impossible pour: the target shakes (~0.3 s), the tube stays lifted", shakeTicks >= 15 && shakeTicks <= 25 && r.engine.selected == sol[1].from, "(\(shakeTicks) ticks)")
    }
    r.tapTube(sol[1].from)
    r.runUntilIdle()
    // play it out: corks, the win, the celebration
    r.haptics.removeAll()
    var corkHaptics = 0, completes = 0
    for (k, m) in sol.enumerated().dropFirst() {
        let before = r.engine.tubes
        r.tapTube(m.from); r.run(0.15)
        r.tapTube(m.to)
        if LabSortRules.isComplete(r.engine.tubes[m.to]) && !LabSortRules.isComplete(before[m.to]) { completes += 1 }
        if k < sol.count - 1 { r.runUntilIdle() }
    }
    check("the last pour solves it", r.engine.phase == .solved)
    let solvedAt = r.clock
    let early = r.engine.phase
    r.tap(400)
    check("a tap while the last pour lands does not skip the celebration", r.engine.phase == early && r.engine.phase == .solved)
    celebrationFrames = r.runUntilIdle()
    corkHaptics = r.haptics.filter { $0.firm }.count
    check("every new cork and the win: a firm haptic each", corkHaptics == completes + 1, "(\(corkHaptics) firm for \(completes) corks + the win)")
    check("light haptics: one per lift and one per pour", r.haptics.filter { !$0.firm }.count == 2 * (sol.count - 1) + 0, "(\(r.haptics.filter { !$0.firm }.count))")
    check("the celebration plays (~2.5 s), then the clock stops by itself", celebrationFrames > 150 && celebrationFrames < 230 && !r.view.isTicking,
          String(format: "(%d ticks over %.1f s)", celebrationFrames, r.clock - solvedAt))
    check("the solved card, left alone for a minute: no ticks", r.run(60) == 0)
    r.tap(400)
    check("a tap: the next level", r.engine.phase == .playing && r.engine.level == 2 && !r.view.isTicking)
    let starts = r.logs.filter { $0.contains("start") }.count, solves = r.logs.filter { $0.contains("solved") }.count
    check("the log: each level start and each solve once", starts == 2 && solves == 1, "\(r.logs)")

    // paused: no clock at all, even mid-pour; everything jumps to its end
    let p = Rig(defaults: freshDefaults("pause"))
    p.engine.maxTubes = 12
    p.tap(500)
    let s2 = LabSortSolver.solve(p.engine.tubes).moves!
    p.tapTube(s2[0].from); p.runUntilIdle(); p.tapTube(s2[0].to); p.run(0.1)
    let moving = p.view.isTicking
    p.view.paused = true
    check("paused mid-pour: the clock stops at once, the pour is finished", moving && !p.view.isTicking && p.view.motion.pours.isEmpty)
    check("paused: no ticks for a minute", p.run(60) == 0)
    p.view.paused = false
    check("unpaused with nothing moving: still no clock", !p.view.isTicking)
}

// ============================================================ 6. the pouring tube stays on the bar
print("\nthe pour stays inside the bar (the tilted tube's highest and lowest painted pixel, every frame):")
do {
    var top = CGFloat.infinity, bottom = -CGFloat.infinity, worst = ""
    let sc: CGFloat = 2, pad: CGFloat = 12
    for w in [572, 988] as [CGFloat] {
        let n = w < 700 ? 11 : 12
        let L = LabSortLayout(width: w, count: n)
        for (a, b) in [(0, 1), (1, 0), (0, n - 1), (n - 1, 0), (n / 2, n / 2 + 1)] {
            let p = LabSortEngine.Pour(from: a, to: b, colour: 1, amount: 2, sourceBefore: [3, 1, 1], targetBefore: [1],
                                       completes: false, solves: false)
            let m = LabSortMotion.PourMove(pour: p, start: 0, travel: LabSortMotion.travelTime(abs(L.centre(b) - L.centre(a))), fromLift: LabSortLayout.lift)
            var t = 0.0
            while t < m.end {
                let pose = LabSortArt.sourcePose(m, L, t)
                let (rep, g) = newSheet(Int(w * sc), Int((H + 2 * pad) * sc))
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
                drawTopDown(g, origin: .zero, scale: sc, height: H + 2 * pad) {
                    LabSortArt.drawTube(at: CGPoint(x: pose.mouth.x, y: pose.mouth.y + pad), angle: pose.angle, width: L.tubeWidth,
                                        layers: [(3, 1), (1, 1), (1, 1)], glow: 0, cork: nil)
                }
                NSGraphicsContext.restoreGraphicsState()
                let data = rep.bitmapData!
                var hi = CGFloat.infinity, lo = -CGFloat.infinity
                for y in 0..<rep.pixelsHigh {
                    var any = false
                    for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 40 { any = true; break }
                    if any { hi = min(hi, CGFloat(y) / sc - pad); lo = max(lo, CGFloat(y + 1) / sc - pad) }
                }
                if hi < top { top = hi; worst = "\(Int(w)) pt, \(a)->\(b), t \(String(format: "%.2f", t))" }
                bottom = max(bottom, lo)
                t += 1.0 / 60
            }
        }
    }
    check("never above the top edge, never below the bottom", top >= 0 && bottom <= H,
          String(format: "(highest pixel %.1f pt from the top at %@; lowest %.1f)", top, worst, bottom))
    let lifted = LabSortLayout.rimY - LabSortLayout.lift - 0.2
    check("a lifted tube's lip stays under the top edge", lifted >= 0, String(format: "(%.1f pt)", lifted))
}

// ============================================================ 7. both hosts, and a frame's cost
print("\nhosts and cost:")
/// A rig at `width` playing level `level`, after `moves` of the solver's pours (each one settled).
func rig(_ width: CGFloat, level: Int, moves k: Int, name: String, seed: UInt64 = 5) -> (Rig, [LabSortSolver.Move]) {
    let d = freshDefaults(name)
    d.set(level, forKey: LabSortEngine.levelKey)
    d.set(level - 1, forKey: LabSortEngine.solvedKey)
    let r = Rig(width: width, defaults: d, seed: seed)
    r.tap(width / 2)
    let sol = LabSortSolver.solve(r.engine.tubes).moves!
    for m in sol.prefix(k) { r.tapTube(m.from); r.runUntilIdle(); r.tapTube(m.to); r.runUntilIdle() }
    return (r, Array(sol.dropFirst(k)))
}
do {
    var worst = 0.0, apart = 999.0
    for w in [988, 572] as [CGFloat] {
        let (r, rest) = rig(w, level: 12, moves: 6, name: "hosts\(Int(w))")
        var states: [Rig] = [r]
        r.tapTube(rest[0].from); r.run(0.05)
        let a1 = viewPixels(r.view, flipped: false), b1 = viewPixels(r.view, flipped: true)
        worst = max(worst, meanDiff(a1, b1))
        r.tapTube(rest[0].to); r.run(0.2)
        let a2 = viewPixels(r.view, flipped: false), b2 = viewPixels(r.view, flipped: true)
        worst = max(worst, meanDiff(a2, b2))
        states.removeAll()
        let title = Rig(width: w, defaults: freshDefaults("hosts-title\(Int(w))"))
        worst = max(worst, meanDiff(viewPixels(title.view, flipped: false), viewPixels(title.view, flipped: true)))
        // upside down would be far apart: proves the comparison would catch a flip
        let (fl, fg) = newSheet(b2.pixelsWide, b2.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: CGFloat(b2.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b2.cgImage!, in: CGRect(x: 0, y: 0, width: b2.pixelsWide, height: b2.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b2, fl))
    }
    // and mid-celebration
    let (s, rest) = rig(988, level: 3, moves: 0, name: "hosts-win")
    for m in rest { s.tapTube(m.from); s.runUntilIdle(); s.tapTube(m.to); s.runUntilIdle(limit: 0.9) }
    s.run(0.4)
    worst = max(worst, meanDiff(viewPixels(s.view, flipped: false), viewPixels(s.view, flipped: true)))
    check("the same picture on a bottom-up and a top-down host (title, play, pour, celebration)", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))

    /// A frame's cost in a 2x bitmap (the stills' way) and through a layer-backed window (the bar's way: Core Animation
    /// draws the view, as in tools/preview/drawcost.swift), in ms.
    func cost(_ v: LabSortView, _ what: String) -> (bitmap: Double, layer: Double) {
        let W = v.bounds.width
        let (_, g) = newSheet(Int(W * 2), Int(H * 2))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        for _ in 0..<10 { drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) } }
        let n = 200, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: H) { v.draw(v.bounds) } }
        NSGraphicsContext.restoreGraphicsState()
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
        let frame = v.frame
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: W, height: H), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        root.wantsLayer = true
        win.contentView = root
        v.frame = root.bounds
        root.addSubview(v)
        win.orderFrontRegardless()
        v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
        var times: [Double] = []
        for _ in 0..<60 {
            v.needsDisplay = true
            let t1 = CACurrentMediaTime()
            v.displayIfNeeded()
            CATransaction.flush()
            times.append((CACurrentMediaTime() - t1) * 1000)
        }
        let scale = win.backingScaleFactor
        v.removeFromSuperview(); win.orderOut(nil)
        v.frame = frame
        times.sort()
        let layer = times[times.count / 2]
        print(String(format: "  frame cost, %@: %.2f ms in a 2x bitmap (%.1f%% of a core at 60 fps), %.2f ms through a layer-backed window (%.0fx; %.1f%%), only while it moves",
                     what, ms, ms * 60 / 10, layer, scale, layer * 60 / 10))
        return (ms, layer)
    }
    let (p, prest) = rig(988, level: 19, moves: 4, name: "cost")
    p.tapTube(prest[0].from); p.runUntilIdle(); p.tapTube(prest[0].to); p.run(0.2)
    let c1 = cost(p.view, "a pour, 12 tubes at 988 pt")
    let c2 = cost(s.view, "the celebration (confetti, card, mug)")
    check("a frame costs under 4 ms", max(c1.bitmap, c2.bitmap) < 4)
    check("through a layer-backed window, a frame costs under 5 ms", max(c1.layer, c2.layer) < 5, String(format: "(%.2f ms)", max(c1.layer, c2.layer)))
}

// ============================================================ 8. stills at real size
/// One picture of a rig's view at the bar's real pixels (2x).
struct Shot { let name: String; let rep: NSBitmapImageRep }
func shot(_ r: Rig, _ name: String) -> Shot { Shot(name: name, rep: viewPixels(r.view)) }

func sheet(_ shots: [Shot], magnify mag: CGFloat, crop: ClosedRange<CGFloat>? = nil, to file: String) {
    let W = shots[0].rep.size.width / 2
    let x0 = crop?.lowerBound ?? 0, x1 = crop?.upperBound ?? W
    let cw = (x1 - x0) * 2 * mag, rowH = H * 2 * mag + 30
    let (rep, g) = newSheet(Int(cw) + 40, Int(rowH * CGFloat(shots.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.name, 20, y0 + H * 2 * mag + 6, size: 16)
        let img = s.rep.cgImage!.cropping(to: CGRect(x: x0 * 2, y: 0, width: (x1 - x0) * 2, height: H * 2))!
        g.cgContext.draw(img, in: CGRect(x: 20, y: y0, width: cw, height: H * 2 * mag))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, file)
}

var stills: [Shot] = []
var stills572: [Shot] = []
do {
    for (w, into) in [(988 as CGFloat, 0), (572, 1)] {
        var list: [Shot] = []
        let t0 = Rig(width: w, defaults: freshDefaults("still-title-new\(Int(w))"))
        list.append(shot(t0, "title, first time (\(Int(w)) pt)"))
        let dT = freshDefaults("still-title\(Int(w))")
        dT.set(7, forKey: LabSortEngine.levelKey); dT.set(6, forKey: LabSortEngine.solvedKey)
        list.append(shot(Rig(width: w, defaults: dT), "title, level 7 reached"))

        let (r, rest) = rig(w, level: 9, moves: 5, name: "still-play\(Int(w))")
        r.tapTube(rest[0].from); r.runUntilIdle()
        list.append(shot(r, "level 9 mid-play, a tube lifted (it glows)"))
        r.tapTube(rest[0].to)
        let m = r.view.motion.pours.last!
        r.clock = m.start + m.travel * 0.6; list.append(shot(r, "pour: on its way over, tilting"))
        r.clock = m.flowStart + LabSortMotion.flowTime * 0.45; list.append(shot(r, "pour: the stream (the level rises in the target)"))
        r.clock = m.flowEnd + m.travel * 0.5; list.append(shot(r, "pour: going home"))
        r.clock = m.end + 0.01; r.view.tick(); r.runUntilIdle()
        // on to the first new cork
        var k = 1
        var corked = false
        while k < rest.count && !corked {
            let before = r.engine.tubes[rest[k].to]
            r.tapTube(rest[k].from); r.runUntilIdle(); r.tapTube(rest[k].to)
            if LabSortRules.isComplete(r.engine.tubes[rest[k].to]) && !LabSortRules.isComplete(before) {
                let pm = r.view.motion.pours.last!
                r.clock = pm.flowEnd + 0.12; r.view.tick()
                list.append(shot(r, "a tube full of one colour: the cork drops in, sparkles"))
                corked = true
            }
            r.runUntilIdle(); k += 1
        }
        list.append(shot(r, "corked, the puzzle sitting still (no clock)"))
        let invalid = (0..<r.engine.tubes.count).first { j in
            r.engine.tubes.indices.contains(j) && !r.engine.tubes[j].isEmpty && !LabSortRules.isComplete(r.engine.tubes[j]) }
        if let a = invalid, let b = (0..<r.engine.tubes.count).first(where: { $0 != a && LabSortRules.pourAmount(from: r.engine.tubes[a], to: r.engine.tubes[$0]) == 0 }) {
            r.tapTube(a); r.runUntilIdle(); r.tapTube(b); r.run(0.06)
            list.append(shot(r, "an impossible pour: the target shakes"))
            r.runUntilIdle(); r.tapTube(a); r.runUntilIdle()
        }
        for m in rest.dropFirst(k) { r.tapTube(m.from); r.runUntilIdle(); r.tapTube(m.to); r.runUntilIdle(limit: 0.8) }
        while !r.view.motion.hasPendingCelebration && r.view.motion.celebration == nil && r.view.isTicking { r.run(1.0 / 60) }
        while r.view.motion.celebration == nil && r.view.isTicking { r.run(1.0 / 60) }
        r.run(0.3); list.append(shot(r, "solved: confetti from the tubes, the card pops, the mug comes up"))
        r.run(0.7); list.append(shot(r, "solved: the mug cheers"))
        r.runUntilIdle(); list.append(shot(r, "solved, settled (no clock): tap for the next level"))
        if into == 0 { stills = list } else { stills572 = list }
    }
    sheet(stills, magnify: 1, to: path("real"))
    sheet(stills572, magnify: 1, to: path("real572"))
    sheet(stills, magnify: 3, crop: 0...330, to: outPath)
    sheet(stills572, magnify: 3, crop: 242...572, to: path("572"))
}

// the reagents close up: every colour and its mark, real pixels magnified 6x
do {
    let d = freshDefaults("reagents")
    let r = Rig(width: 988, defaults: d)
    r.engine.play(rack: (0..<10).map { [$0, $0, ($0 + 1) % 10, $0] } + [[], []], level: 20)
    let full = viewPixels(r.view)
    let L = r.view.layout
    let x0 = L.centre(0) - L.pitch / 2, x1 = L.centre(11) + L.pitch / 2
    let mag: CGFloat = 4
    let (rep, g) = newSheet(Int((x1 - x0) * 2 * mag) + 40, Int(H * 2 * mag) + 40)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    g.cgContext.interpolationQuality = .none
    let crop = full.cgImage!.cropping(to: CGRect(x: x0 * 2, y: 0, width: (x1 - x0) * 2, height: H * 2))!
    g.cgContext.draw(crop, in: CGRect(x: 20, y: 10, width: (x1 - x0) * 2 * mag, height: H * 2 * mag))
    label("the ten reagents and their marks (red heart, blue diamond, yellow dot, green plus, violet cross, orange triangle, cyan ring, pink bar, white square, brown pair), real pixels x4",
          20, H * 2 * mag + 16, size: 15)
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("reagents"))
}

// ============================================================ 9. the solver plays a level (GIF, real 2x pixels)
do {
    let (r, sol) = rig(988, level: 7, moves: 0, name: "gif", seed: 11)
    var frames: [CGImage] = []
    let fps = 30.0
    func film(_ seconds: Double) {
        let end = r.clock + seconds
        while r.clock < end - 1e-9 {
            r.clock += 1 / fps
            if r.view.isTicking { r.view.tick() }
            frames.append(viewPixels(r.view).cgImage!)
        }
    }
    film(0.6)
    for m in sol {
        r.tapTube(m.from); film(0.22)
        r.tapTube(m.to); film(0.5)
    }
    film(3.0)
    r.tap(500); film(0.8)
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("solver", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print("\nGIF: the solver plays level 7 (\(sol.count) pours), \(frames.count) frames")

    // one pour, close up and slowed down 3x (real pixels x4), to judge the motion
    let (q, qs) = rig(988, level: 7, moves: 2, name: "gif-pour", seed: 11)
    let m = qs[0]
    let L = q.view.layout
    let lo = min(L.centre(m.from), L.centre(m.to)) - 40, hi = max(L.centre(m.from), L.centre(m.to)) + 40
    var close: [CGImage] = []
    q.tapTube(m.from)
    for k in 0..<36 {
        if k == 9 { q.tapTube(m.to) }
        q.clock += 1.0 / 90
        if q.view.isTicking { q.view.tick() }
        let full = viewPixels(q.view)
        let crop = full.cgImage!.cropping(to: CGRect(x: lo * 2, y: 0, width: (hi - lo) * 2, height: H * 2))!
        let (rep, g) = newSheet(Int((hi - lo) * 2 * 4), Int(H * 2 * 4))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        g.cgContext.interpolationQuality = .none
        g.cgContext.draw(crop, in: CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        close.append(rep.cgImage!)
    }
    for _ in 0..<40 {
        q.clock += 1.0 / 90
        if q.view.isTicking { q.view.tick() }
        let full = viewPixels(q.view)
        let crop = full.cgImage!.cropping(to: CGRect(x: lo * 2, y: 0, width: (hi - lo) * 2, height: H * 2))!
        let (rep, g) = newSheet(Int((hi - lo) * 2 * 4), Int(H * 2 * 4))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        g.cgContext.interpolationQuality = .none
        g.cgContext.draw(crop, in: CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        close.append(rep.cgImage!)
    }
    let d2 = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("pour", "gif")) as CFURL, UTType.gif.identifier as CFString, close.count, nil)!
    CGImageDestinationSetProperties(d2, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in close { CGImageDestinationAddImage(d2, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / 30]] as CFDictionary) }
    CGImageDestinationFinalize(d2)
}

for s in suites { UserDefaults.standard.removePersistentDomain(forName: s) }
print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED")
      + "\nwrote \(outPath) (988 pt, x3), -572.png, -real.png, -real572.png, -reagents.png, -solver.gif, -pour.gif")
if failures > 0 { exit(1) }
