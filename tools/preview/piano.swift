import Cocoa
import ImageIO
import UniformTypeIdentifiers
import CoreAudio
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// The piano, proved offscreen: the view exactly as the app builds it (PianoView(), wired), where every tap lands at
// 988 and 572 pt (every key's column, the edges, the ‹ and the chip), one tap = one note whichever way the bar delivers
// it (touch-down + release de-duped, chords, release-only), the demos (every note on the keyboard, played in full in
// virtual time, stopped by a key), the clock (60 fps only while something moves, nothing at rest or paused; the same
// moment the same picture at any frame rate), the cached keyboard at full resolution (2x minimum, even through a 1x
// context), the
// sound (rendered offline: attack, decay, pitch, level, no clipping, no DC, sample-accurate timing, 16 voices), the
// engine (runs only while open; no output = silent, never a crash), both hosts, nothing poking out of the bar, a
// frame's cost (bitmap and layer-backed window), stills at real size at both widths, a GIF of a demo and the demos
// as .wav files to listen to.
//
//   bash tools/preview.sh piano out.png  ->  out.png (real 2x pixels), -zoom.png, -demo.gif, -<song>.wav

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

/// A 2x bitmap averaged over each 2x2 block: what the same picture is at 1x, made from its 2x pixels.
func halve(_ a: NSBitmapImageRep) -> NSBitmapImageRep {
    let (o, _) = newSheet(a.pixelsWide / 2, a.pixelsHigh / 2)
    for y in 0..<o.pixelsHigh { for x in 0..<o.pixelsWide { for c in 0..<4 {
        var sum = 0
        for dy in 0..<2 { for dx in 0..<2 { sum += Int(a.bitmapData![(2 * y + dy) * a.bytesPerRow + (2 * x + dx) * 4 + c]) } }
        o.bitmapData![y * o.bytesPerRow + x * 4 + c] = UInt8((sum + 2) / 4)
    } } }
    return o
}
/// The mean difference between a and b moved dx pixels sideways, over the given columns of a.
func shiftedDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, dx: Int, columns: Range<Int>) -> Double {
    var total = 0.0, n = 0
    for y in 0..<a.pixelsHigh { for x in columns where x + dx >= 0 && x + dx < b.pixelsWide { for c in 0..<4 {
        total += abs(Double(a.bitmapData![y * a.bytesPerRow + x * 4 + c]) - Double(b.bitmapData![y * b.bytesPerRow + (x + dx) * 4 + c]))
        n += 1
    } } }
    return total / Double(max(n, 1))
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}
func f1(_ x: Double) -> String { String(format: "%.1f", x) }
func f2(_ x: Double) -> String { String(format: "%.2f", x) }

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }

/// A PianoView built exactly as the app builds it, on a virtual clock, with no audio engine (offline checks).
final class Rig {
    var clock: Double = 1000
    let view: PianoView
    var logs: [String] = []
    var exits = 0, touches = 0, haptics = 0
    init(width: CGFloat = 988, engine: Bool = false) {
        view = PianoView()
        view.synth.engineAllowed = engine
        view.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        view.now = { [unowned self] in self.clock }
        view.log = { [unowned self] in self.logs.append($0) }
        view.onExit = { [unowned self] in self.exits += 1 }
        view.onTouch = { [unowned self] in self.touches += 1 }
        view.onHaptic = { [unowned self] _ in self.haptics += 1 }
    }
    var kb: PianoKeyboard { view.keyboard }
    /// Moves time the way the run loop would: a frame every 1/fps s (the view's own rate, 60) while its clock runs,
    /// nothing otherwise.
    func run(_ dt: Double, fps: Double = PianoView.fps, onFrame: (() -> Void)? = nil) {
        let end = clock + dt
        while clock < end - 1e-9 {
            if view.isTicking { clock = min(end, clock + 1.0 / fps); view.tick(); onFrame?() } else { clock = end }
        }
    }
    func tapKey(_ m: Int) { view.release(atX: kb.centerX(m)) }
    func pixels(flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
        let W = view.bounds.width
        let (b, g) = newSheet(Int(W * scale), Int(30 * scale))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        drawTopDown(g, origin: .zero, scale: scale, height: 30, flipped: flipped) { view.draw(view.bounds) }
        NSGraphicsContext.restoreGraphicsState()
        return b
    }
}

/// A song's place in the chip's list, by its name.
func song(_ name: String) -> Int {
    guard let i = PianoSong.all.firstIndex(where: { $0.name == name }) else { fatalError("no song called \(name)") }
    return i
}
/// A song's .wav name: "Ala Dal’ouna" -> "ala-dalouna", "Frère Jacques" -> "frere-jacques".
func slug(_ name: String) -> String {
    name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
        .split(separator: " ").joined(separator: "-")
}

// ============================================================ 1. the view as the app builds it
print("the view, built as the app builds it (PianoView()):")
do {
    let v = PianoView()
    check("PianoView() is wired (tapViewWiringProblem == nil)", tapViewWiringProblem(v) == nil, tapViewWiringProblem(v) ?? "")
    let asGame: BarGameView = v
    check("it is a BarGame, a borderless button whose action is its own", gameWiringProblem(asGame) == nil && !v.isBordered
          && v.target === v && v.action != nil && v.bezelStyle == .regularSquare && v.title.isEmpty)
    check("988 x 30, top-down, layer-backed", v.frame.size == NSSize(width: 988, height: 30) && v.isFlipped && v.wantsLayer)
    check("it asks for direct touches (touch-down, if the bar sends them)", v.allowedTouchTypes.contains(.direct))
    check("it starts paused: no timer, no engine, nothing drawn yet", v.paused && !v.isTicking && !v.synth.wanted && v.framesDrawn == 0)
    let other = PianoView(frame: NSRect(x: 0, y: 0, width: 600, height: 30))
    check("built any other way (init(frame:)) it is wired too", tapViewWiringProblem(other) == nil)
}

// ============================================================ 2. the layout and where every tap lands
print("\nthe keyboard and where every tap lands:")
for W in [988, 572, 700, 1000, 820] as [CGFloat] {
    let kb = PianoKeyboard(width: W)
    let keysAll = Array(kb.low...kb.high)
    // every key: the middle of its column plays it; the middle of a white key's lower half plays the white key
    var wrong: [String] = []
    for m in keysAll {
        guard let c = kb.column(m) else { wrong.append("\(PianoKeyboard.name(m)) has no column"); continue }
        let mid = (c.lowerBound + c.upperBound) / 2
        if kb.zone(at: mid) != .key(m) { wrong.append("\(PianoKeyboard.name(m)) at \(f1(Double(mid)))") }
        if kb.zone(at: c.lowerBound + 0.01) != .key(m) || kb.zone(at: c.upperBound - 0.01) != .key(m) { wrong.append("\(PianoKeyboard.name(m)) edges") }
    }
    for (i, m) in kb.whites.enumerated() where kb.zone(at: kb.whiteRect(i).midX) != .key(m) { wrong.append("white \(PianoKeyboard.name(m)) centre") }
    // the columns tile the keyboard: no gap, no overlap, left to right in pitch order
    let cols = keysAll.compactMap { m in kb.column(m).map { (m, $0) } }.sorted { $0.1.lowerBound < $1.1.lowerBound }
    var tiled = cols.first?.1.lowerBound == kb.keys.minX && cols.last?.1.upperBound == kb.keys.maxX
    for k in 1..<cols.count where abs(cols[k].1.lowerBound - cols[k - 1].1.upperBound) > 0.001 || cols[k].0 != cols[k - 1].0 + 1 { tiled = false }
    let widths = cols.map { $0.1.upperBound - $0.1.lowerBound }
    let narrowest = widths.min() ?? 0, blackW = kb.blackWidth
    let whiteCols = cols.filter { !PianoKeyboard.isBlack($0.0) }.map { $0.1.upperBound - $0.1.lowerBound }
    check("\(Int(W)) pt: \(kb.rangeName), \(kb.whites.count) white keys of \(f1(Double(kb.whiteWidth))) pt, black \(f1(Double(blackW))) pt",
          wrong.isEmpty && tiled, wrong.isEmpty ? "" : "wrong: \(wrong.prefix(4))")
    check("\(Int(W)) pt: every key's tap column is fair: black \(f1(Double(blackW))) pt, whites \(f1(Double(whiteCols.min() ?? 0)))-\(f1(Double(whiteCols.max() ?? 0))) pt",
          narrowest >= 0.45 * kb.whiteWidth && blackW <= 0.6 * kb.whiteWidth,
          "(narrowest \(f1(Double(narrowest))) = \(Int((narrowest / kb.whiteWidth * 100).rounded()))% of a white key)")
    // a white key's centre is never near a black column: room for the finger either side
    let margin = kb.whites.indices.map { i -> CGFloat in
        let x = kb.whiteRect(i).midX
        return kb.blacks.compactMap { kb.blackRect($0) }.map { min(abs(x - $0.minX), abs(x - $0.maxX)) }.min() ?? 99 }.min() ?? 0
    check("\(Int(W)) pt: aiming at a white key's middle leaves \(f1(Double(margin))) pt before a black key", margin >= 0.22 * kb.whiteWidth)
    // the edges
    let edges: [(String, CGFloat, PianoKeyboard.Zone)] = [
        ("left of the bar", -6, .back), ("x 0", 0, .back), ("the ‹'s right edge", 27.9, .back),
        ("the chip's left edge", 28.1, .chip), ("the chip's middle", kb.chip.midX, .chip), ("the chip's right edge", kb.chip.maxX - 0.1, .chip),
        ("just before the keys", kb.keys.minX - 0.4, .key(kb.whites[0])), ("the first key's edge", kb.keys.minX, .key(kb.whites[0])),
        ("the last key's edge", kb.keys.maxX - 0.05, .key(kb.high)), ("just past the keys", kb.keys.maxX + 0.4, .key(kb.high)),
        ("the mug", kb.mug.midX, .mug), ("the bar's right end", W - 0.5, .mug), ("past the right end", W + 8, .mug)]
    let bad = edges.filter { kb.zone(at: $0.1) != $0.2 }.map { "\($0.0) (x \(f1(Double($0.1))))" }
    check("\(Int(W)) pt: the edges, the ‹ (0-28) and the chip (\(Int(kb.chip.minX))-\(Int(kb.chip.maxX))), the mug (\(Int(kb.mug.minX))-\(Int(W)))",
          bad.isEmpty, bad.isEmpty ? "" : "\(bad)")
    check("\(Int(W)) pt: the parts fit in order: ‹ < chip < keys < mug", PianoKeyboard.backWidth < kb.chip.minX && kb.chip.maxX < kb.keys.minX
          && kb.keys.maxX < kb.mug.minX && kb.mug.maxX <= W && kb.keys.minX.truncatingRemainder(dividingBy: 0.5) == 0)
}
check("988 pt (her bar) is C3-C6, 22 white keys of 38 pt", PianoKeyboard(width: 988).rangeName == "C3-C6" && PianoKeyboard(width: 988).whiteWidth == 38)
check("572 pt is C4-C6, two octaves", PianoKeyboard(width: 572).rangeName == "C4-C6")

// ============================================================ 3. one tap, one note
print("\none tap = one note (the tap tracker):")
do {
    var t = PianoTapTracker()
    check("release only (touches never come): every release plays, even the same key 0.12 s apart",
          t.release(x: 200, at: 0) == 200 && t.release(x: 200, at: 0.12) == 200 && t.release(x: 330, at: 0.2) == 330)
    t = PianoTapTracker()
    t.down(x: 200, at: 0, id: "a", actsNow: true)
    check("touch-down played it: its release 90 ms later is dropped", t.release(x: 200, at: 0.09) == nil && t.touches.isEmpty)
    t.down(x: 200, at: 1, id: "b", actsNow: true)
    check("the finger rolled 9 pt before lifting: still the same tap", t.release(x: 209, at: 1.1) == nil)
    t.down(x: 200, at: 2, id: "c", actsNow: true)
    check("a release far away is another finger: it plays", t.release(x: 420, at: 2.05) == 420)
    _ = t.up(x: 200, id: "c", at: 2.1, cancelled: false)
    check("...and the first finger's release is still recognised", t.release(x: 201, at: 2.12) == nil)
    t = PianoTapTracker()
    for (x, id) in [(100.0, "1"), (140.0, "2"), (180.0, "3")] { t.down(x: CGFloat(x), at: 5, id: id, actsNow: true) }
    let chordRelease = t.release(x: 141, at: 5.1)
    check("a chord (3 fingers land): one release action claims one of them", chordRelease == nil && t.touches.count == 2)
    for id in ["1", "3"] { _ = t.up(x: nil, id: id, at: 5.15, cancelled: false) }
    check("...the other two lift; 1 s later they are forgotten", t.release(x: 600, at: 6.3) == 600 && t.touches.isEmpty)
    t = PianoTapTracker()
    t.down(x: 300, at: 10, id: "h", actsNow: true)
    check("a key held 3 s: its release is still the same tap", t.release(x: 300, at: 13) == nil)
    t.down(x: 300, at: 20, id: "lost", actsNow: true)
    check("a landing whose release never came is forgotten after 4 s: the next tap there plays", t.release(x: 300, at: 24.5) == 300)
    t = PianoTapTracker()
    t.down(x: 60, at: 30, id: "chip", actsNow: false)
    let lift = t.up(x: 61, id: "chip", at: 30.1, cancelled: false)
    check("the chip (or ‹, or mug) acts when the finger lifts, once", lift == 60 && t.release(x: 61, at: 30.12) == nil)
    t.down(x: 60, at: 31, id: "chip2", actsNow: false)
    check("...or on the release action, if that comes first, and not again on the lift",
          t.release(x: 60, at: 31.1) == 60 && t.up(x: 60, id: "chip2", at: 31.12, cancelled: false) == nil)
    t.down(x: 60, at: 32, id: "cx", actsNow: false)
    check("a cancelled touch does nothing", t.up(x: 60, id: "cx", at: 32.1, cancelled: true) == nil)
    t = PianoTapTracker()
    t.down(x: 500, at: 40, id: nil, actsNow: true)
    check("no identity from the bar: matched by position", t.up(x: 502, id: nil, at: 40.1, cancelled: false) == nil && t.release(x: 503, at: 40.11) == nil)
    check("a release with no position and nothing down: nothing to play", t.release(x: nil, at: 41) == nil)
}

print("\nthe view's input (virtual clock, no audio engine):")
do {
    PianoView.sawTouchDown = false; PianoView.toldReleaseOnly = false
    let r = Rig()
    r.view.paused = false
    let kb = r.kb
    r.tapKey(60); r.run(0.15); r.tapKey(60); r.run(0.15); r.tapKey(64)
    check("release-only taps: three taps, three notes (the same key twice)", r.view.notesPlayed == 3 && r.view.synth.notesPosted == 3)
    r.run(0.3); r.tapKey(67); r.run(0.3); r.tapKey(72)
    check("after 5 release-only notes the log says so, once", r.logs.filter { $0.hasPrefix("piano: release-only input") }.count == 1,
          "\(r.logs.filter { $0.contains("input") })")
    let before = r.view.notesPlayed
    r.view.touchDown([(x: kb.centerX(60), id: AnyHashable("f1")), (x: kb.centerX(64), id: AnyHashable("f2")), (x: kb.centerX(67), id: AnyHashable("f3"))])
    check("touch-down: a chord of three sounds at once", r.view.notesPlayed == before + 3 && r.view.scene.glow(64, at: r.clock) == 1)
    check("...and the log says touch-down input works, once", r.logs.filter { $0 == "piano: touch-down input works" }.count == 1)
    r.run(0.1)
    r.view.release(atX: kb.centerX(64) + 3)
    r.view.touchUp([(x: kb.centerX(60), id: AnyHashable("f1")), (x: kb.centerX(64), id: AnyHashable("f2")), (x: kb.centerX(67), id: AnyHashable("f3"))], cancelled: false)
    check("...its release adds nothing", r.view.notesPlayed == before + 3)
    r.run(0.2)
    r.view.touchDown([(x: kb.centerX(62), id: AnyHashable("g"))]); r.run(0.08); r.view.release(atX: kb.centerX(62))
    check("touch-down then release of one tap: one note", r.view.notesPlayed == before + 4)
    r.view.release(atX: nil)
    check("a release with no position plays nothing and is logged once", r.view.notesPlayed == before + 4
          && r.logs.filter { $0.hasPrefix("piano: a tap without a position") }.count == 1)
    let n0 = r.view.notesPlayed
    r.view.release(atX: kb.mug.midX)
    check("a tap on the mug: a hop and sparkles, no note", r.view.notesPlayed == n0 && r.view.scene.mugTapAt == r.clock)
    r.view.release(atX: kb.chip.midX)
    check("the chip starts the first demo (\(PianoSong.all[0].name))", r.view.scene.demo?.song == 0 && r.view.synth.notesPosted >= n0 + PianoSong.all[0].notes.count)
    r.run(1.0)
    r.view.release(atX: kb.chip.midX)
    check("the chip again, mid-song: the next song (\(PianoSong.all[1].name))", r.view.scene.demo?.song == 1 && r.view.demosPlayed == 2)
    r.run(0.7)
    r.tapKey(65)
    check("a key stops the demo (and plays)", r.view.scene.demo == nil && r.view.scene.glow(65, at: r.clock) == 1)
    r.view.release(atX: 10)
    check("the ‹ calls onExit", r.exits == 1)
    r.view.release(atX: kb.chip.midX); r.run(0.3); r.view.release(atX: 14)
    check("the ‹ during a demo stops it too", r.exits == 2 && r.view.scene.demo == nil)
    check("every tap told the app (its idle clock)", r.touches >= 15, "(\(r.touches) taps)")
    r.view.paused = true
    let closed = r.logs.last ?? ""
    check("closing logs the notes she played", closed.hasPrefix("piano: closed, \(r.view.notesPlayed) notes played"), "('\(closed)')")
    let opens = r.logs.filter { $0.hasPrefix("piano: open") }
    check("opening logged once, with the bar's width and range", opens.count == 1 && opens[0].contains("988 pt, C3-C6"), "('\(opens.first ?? "")')")
    let perNote = r.logs.filter { $0.contains("note") && !$0.hasPrefix("piano: closed") && !$0.contains("release-only") }
    check("nothing is logged per note", perNote.isEmpty, "\(perNote)")
    // a tap while paused (the host's flag was stale): it means she can see it; the piano opens and plays
    let p = Rig(); p.tapKey(60)
    check("a tap on a paused piano opens it and plays", !p.view.paused && p.view.notesPlayed == 1)
    p.view.paused = true
}

// ============================================================ 4. the demos
print("\nthe demos:")
do {
    // every keyboard the piano can be: her bar (C3-C6), the narrowest (572 pt: C4-C6), and between
    let keyboards = [572, 700, 820, 988, 1000].map { PianoKeyboard(width: CGFloat($0)) }
    print("  in the chip's order (\(PianoSong.all.count) songs; * reconstructed from memory: Ahmad's ear decides):")
    for s in PianoSong.all {
        print("    \(s.reconstructed ? "*" : " ") \(s.name)  (\(s.credit))")
    }
    check("every song is here: the eight Ahmad asked for and the first four", ["Ya Ana Ya Ana", "Zourouni", "Ala Dal’ouna", "Lamma Bada",
          "Salma Ya Salama", "Ala Rozana", "Wa Habibi", "Koullouna lil Watan", "Dabke", "Twinkle", "Ode to Joy", "Frère Jacques"]
          .allSatisfy { n in PianoSong.all.contains { $0.name == n } } && PianoSong.all.count == 12)
    check("names and .wav names are all different; every song says who made it",
          Set(PianoSong.all.map(\.name)).count == PianoSong.all.count && Set(PianoSong.all.map { slug($0.name) }).count == PianoSong.all.count
          && PianoSong.all.allSatisfy { !$0.credit.isEmpty })
    for s in PianoSong.all {
        let inRange = s.notes.allSatisfy { n in keyboards.allSatisfy { $0.contains(n.midi) } }
        let ordered = zip(s.notes, s.notes.dropFirst()).allSatisfy { $0.t <= $1.t }
        let sane = s.notes.allSatisfy { $0.length > 0.05 && $0.velocity > 0.3 && $0.velocity <= 1 }
        let span = s.notes.map { $0.midi }
        // the timing: the score adds up bar by bar; no note too quick to hear or held too long; a sensible tempo;
        // never more keys at once than a hand plays; and all of it fits the synth's queue with room for her taps
        let onsets = Array(Set(s.notes.map { $0.t })).sorted()
        let gaps = zip(onsets, onsets.dropFirst()).map { $1 - $0 }
        let quickest = gaps.min() ?? 1, longest = s.notes.map(\.length).max() ?? 0
        let barSeconds = s.beat * s.bar
        var most = 0
        for n in s.notes { most = max(most, s.notes.filter { $0.t <= n.t + 1e-9 && $0.t + $0.length > n.t + 1e-9 }.count) }
        check("\(s.name): \(s.notes.count) notes, \(f1(s.length)) s, \(PianoKeyboard.name(span.min()!))-\(PianoKeyboard.name(span.max()!)), on every keyboard",
              inRange && ordered && sane && s.length > 5 && s.length < 32 && s.notes.count >= 12,
              inRange ? "" : "(out of range: \(s.notes.filter { n in !keyboards.allSatisfy { $0.contains(n.midi) } }.map { PianoKeyboard.name($0.midi) }))")
        check("\(s.name): the score reads and adds up (\(Int(s.bar)) beats a bar\(s.pickup > 0 ? ", a pickup of \(f1(s.pickup))" : ""), every bar line on a bar's end)",
              s.problems.isEmpty && s.misplacedBars.isEmpty, s.problems.isEmpty && s.misplacedBars.isEmpty ? "" : "(unread \(s.problems), bar lines \(s.misplacedBars))")
        check("\(s.name): sane timing: notes \(Int(quickest * 1000)) ms apart at the quickest, held \(f2(longest)) s at most, a bar is \(f2(barSeconds)) s, \(most) keys at once at most",
              quickest >= 0.06 && longest <= 3 && barSeconds >= 0.5 && barSeconds <= 3 && most <= 4 && s.notes.count <= 200)
    }
    // the anthem's notes, line by line as the published transcription has them (number notation in C: 5 is G4, 1* is
    // C5), the verse and the refrain; the piano plays each line's top notes in exactly this order
    let tab = """
        5 5 1* 2* 2* 3* 5 5 6 7 7 1* 5 6 7 1*
        5 5 1* 2* 2* 3* 5* 4* 3* 2* 2* 1* 5 6 7 1*
        3* 4* 5* 5* 5* 5* 4* 3* 4* 5* 5* 5* 5*
        4* 3* 2* 2* 2* 2* 1* 7 1* 2* 2* 2* 2*
        5 5 3* 3* 3* 3* 1* 7 6 6 6 6
        4* 2* 5* 7 7 1* 5 6 7 1*
        """
    let degree = [1: 0, 2: 2, 3: 4, 4: 5, 5: 7, 6: 9, 7: 11]
    let tabMidi = tab.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { tok -> Int in
        let up = tok.hasSuffix("*"), d = Int(tok.prefix(1))!
        return 60 + degree[d]! + (up ? 12 : 0)
    }
    let anthem = PianoSong.all[song("Koullouna lil Watan")]
    var tops: [Int] = []
    for t in Array(Set(anthem.notes.map(\.t))).sorted() { tops.append(anthem.notes.filter { $0.t == t }.map(\.midi).max()!) }
    check("the anthem plays the published melody note for note (\(tabMidi.count) notes, verse and refrain)", tops == tabMidi,
          tops == tabMidi ? "" : "(first difference at note \((zip(tops, tabMidi).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(tops.count, tabMidi.count)) + 1))")
    // Mozart: the two phrases of the 40th's theme (bars 1-9), played twice
    let mozart = PianoSong.all[song("Ya Ana Ya Ana")]
    let theme = [75, 74, 74, 75, 74, 74, 75, 74, 74, 82, 82, 81, 79, 79, 77, 75, 75, 74, 72, 72, 74, 72,
                 72, 74, 72, 72, 74, 72, 72, 81, 81, 79, 78, 78, 75, 74, 74, 72, 70, 70]
    let heard = mozart.notes.filter { $0.midi >= 70 }.map(\.midi)
    check("Ya Ana Ya Ana is Mozart's theme (Eb D D, Eb D D, Eb D D Bb...), twice, ending on a G minor chord",
          heard.count == 2 * theme.count && Array(heard.prefix(theme.count)) == theme && Array(heard.dropFirst(theme.count)) == theme
          && Set(mozart.notes.suffix(3).map(\.midi)) == [62, 67, 70])
    // the chip: every name fits it, on one line or two, inside its rim and clear of the progress line; the chip keeps
    // the width that leaves her bar's keys their 38 pt
    var outside: [String] = []
    for s in PianoSong.all {
        let r = PianoKeyboard(width: 988).chip
        let text = PianoArt.chipText(s.name, in: r)
        for line in text.lines {
            let f = line.frame
            if f.minX < r.minX + 15 || f.maxX > r.maxX - 1.5 || f.minY < r.minY + 0.5 || f.maxY > r.maxY - 1.5 { outside.append("\(line.text) \(f)") }
            if f.origin.x * 2 != (f.origin.x * 2).rounded() || f.origin.y * 2 != (f.origin.y * 2).rounded() { outside.append("\(line.text) off the pixel grid") }
        }
    }
    let twoLines = PianoSong.all.filter { PianoKeyboard.chipLines($0.name).lines.count == 2 }.map { PianoKeyboard.chipLines($0.name).lines.joined(separator: " / ") }
    check("the chip's names fit (\(Int(PianoKeyboard.chipWidth)) pt; two lines for \(twoLines.joined(separator: ", ")))",
          outside.isEmpty && PianoKeyboard.chipWidth <= PianoKeyboard.chipWidthLimit && twoLines.count >= 2, outside.isEmpty ? "" : "\(outside)")
    // the chip cycles through every song: each tap plays the next one (mid-song too), and after the last comes the first
    do {
        let r = Rig(); r.view.paused = false
        var played: [Int] = []
        for _ in 0..<(PianoSong.all.count + 2) {
            r.view.release(atX: r.kb.chip.midX)
            played.append(r.view.scene.demo?.song ?? -1)
            r.run(0.4)
        }
        check("each tap on the chip plays the next song, through all \(PianoSong.all.count) and round again", played == (0..<(PianoSong.all.count + 2)).map { $0 % PianoSong.all.count },
              "(\(played))")
        r.run(40)
        check("...a song that ends by itself leaves the chip offering the next one", r.view.scene.demo == nil && r.view.scene.nextSong == 2 && !r.view.isTicking)
        r.view.paused = true
    }
    // each demo plays whole in virtual time: every note lit once, in order, on time; then it ends by itself
    for (i, s) in PianoSong.all.enumerated() {
        let r = Rig(); r.view.paused = false
        r.view.startDemo(i, at: r.clock)
        let t0 = r.view.scene.demo!.t0
        var lit: [(Int, Double)] = []
        var lastLit = Set<Double>()
        while r.view.scene.demo != nil && r.clock < 1000 + 40 {
            r.run(1.0 / 60)
            for n in s.notes where r.view.scene.lights[n.midi]?.at == t0 + n.t && !lastLit.contains(t0 + n.t + Double(n.midi) * 1e-6) {
                lastLit.insert(t0 + n.t + Double(n.midi) * 1e-6); lit.append((n.midi, r.clock - (t0 + n.t)))
            }
        }
        let late = lit.map { $0.1 }.max() ?? 99
        check("\(s.name) plays through: \(lit.count) of \(s.notes.count) notes lit, each within a frame, then it ends",
              lit.count == s.notes.count && late < 1.0 / 60 + 1e-6 && r.view.scene.demo == nil, "(worst \(Int(late * 1000)) ms after its time)")
        r.run(2)
        check("...and the clock stops after it", !r.view.isTicking)
        r.view.paused = true
    }
}

// ============================================================ 5. the clock
print("\nthe clock (frames only while something moves):")
do {
    let r = Rig(); r.view.paused = false
    check("open and still: no timer", !r.view.isTicking)
    r.tapKey(60)
    check("a tap: 60 fps (a 1/60 s timer)", PianoView.fps == 60 && r.view.isTicking && abs((r.view.frameInterval ?? 0) - 1.0 / 60) < 1e-9,
          "(\(f2(1 / (r.view.frameInterval ?? 1))) fps)")
    var frames = 0
    r.run(3) { frames += 1 }
    check("...for the glow, the floating note and the hop, then nothing", !r.view.isTicking && frames <= 80, "(\(frames) frames, \(f2(Double(frames) / 60)) s)")
    r.view.release(atX: r.kb.chip.midX); r.run(1.2)
    check("a demo keeps it going", r.view.isTicking)
    r.view.paused = true
    check("paused mid-demo: no timer, no demo, nothing lit, the synth let go", !r.view.isTicking && r.view.scene.demo == nil
          && r.view.scene.lights.isEmpty && r.view.scene.floaters.isEmpty && !r.view.synth.wanted)
    r.run(5)
    check("...and nothing ticks while paused", !r.view.isTicking)
    r.view.tick()
    check("a stray tick while paused starts nothing", !r.view.isTicking)
}
do {
    // time-based, not frame-based: the same taps and demo, ticked at 30, 60 and 120 fps, light the same notes at the
    // same times and stop at the same moment; any moment is the very same picture (60 fps is smoother, never faster)
    var pics: [NSBitmapImageRep] = [], stops: [Double] = [], lit: [[String]] = []
    for fps in [30.0, 60, 120] {
        let r = Rig(); r.view.paused = false
        let t0 = r.clock
        // every key lit (when, which), seen on every frame: a light lasts 0.45 s or more, so every rate sees each one
        var seen = Set<String>()
        let note: () -> Void = { for (m, l) in r.view.scene.lights { seen.insert(String(format: "%.9f %d", l.at - t0, m)) } }
        r.tapKey(60); r.run(0.2, fps: fps, onFrame: note); r.tapKey(64)
        r.view.startDemo(song("Frère Jacques"), at: r.clock)
        r.run(2.4, fps: fps, onFrame: note)
        pics.append(r.pixels())
        while r.view.isTicking && r.clock < t0 + 30 { r.run(1.0 / fps, fps: fps, onFrame: note) }
        stops.append(r.clock - t0)
        lit.append(seen.sorted())
        r.view.paused = true
    }
    let samePic = max(meanDiff(pics[0], pics[1]), meanDiff(pics[1], pics[2]))
    check("the frame rate never changes the timing: at 30, 60 and 120 fps the same notes light at the same times",
          lit[0] == lit[1] && lit[1] == lit[2] && !lit[0].isEmpty, "(\(lit[0].count) notes; the clock stops at \(stops.map { f2($0) }.joined(separator: " / ")) s)")
    check("...the clock stops within a frame of the same moment, and a moment is the same picture at every rate", samePic == 0
          && (stops.max()! - stops.min()!) < 1.0 / 30 + 1e-9, String(format: "(mean difference %.4f / 255)", samePic))
}

// ============================================================ 6. the sound (offline, the same voices the engine plays)
print("\nthe sound (rendered offline):")
let SR = 48_000.0
func renderOffline(_ events: [(midi: Int, vel: Float, at: Double, length: Double)], seconds: Double, block: Int = 512,
                   before: ((PianoVoices) -> Void)? = nil, during: ((PianoVoices, Double) -> Void)? = nil) -> (samples: [Float], maxVoices: Int) {
    let v = PianoVoices(sampleRate: SR)
    var clock = 0.0
    v.hostNow = { clock }
    v.post(events.map { PianoVoices.Event(kind: .note, midi: Int32($0.midi), velocity: $0.vel, at: $0.at, length: $0.length) })
    before?(v)
    let total = Int(seconds * SR)
    var out = [Float](repeating: 0, count: total)
    var buf = [Float](repeating: 0, count: block)
    var i = 0, most = 0
    while i < total {
        let n = min(block, total - i)
        during?(v, clock)
        buf.withUnsafeMutableBufferPointer { v.render($0.baseAddress!, frames: n) }
        for k in 0..<n { out[i + k] = buf[k] }
        most = max(most, v.activeVoices)
        i += n
        clock += Double(n) / SR
    }
    return (out, most)
}
func rms(_ x: [Float], _ a: Double, _ b: Double) -> Double {
    let i0 = Int(a * SR), i1 = min(x.count, Int(b * SR))
    guard i1 > i0 else { return 0 }
    var s = 0.0
    for i in i0..<i1 { s += Double(x[i]) * Double(x[i]) }
    return (s / Double(i1 - i0)).squareRoot()
}
func db(_ x: Double) -> Double { 20 * log10(max(x, 1e-12)) }
func peak(_ x: [Float]) -> Float { x.reduce(0) { max($0, abs($1)) } }
func goertzel(_ x: [Float], _ a: Double, _ b: Double, freq: Double) -> Double {
    let i0 = Int(a * SR), i1 = Int(b * SR)
    let w = 2 * Double.pi * freq / SR, c = 2 * cos(w)
    var s1 = 0.0, s2 = 0.0
    for i in i0..<i1 { let s0 = Double(x[i]) + c * s1 - s2; s2 = s1; s1 = s0 }
    return (s1 * s1 + s2 * s2 - c * s1 * s2).squareRoot()
}
do {
    // one A4, full velocity, ringing out (her tap)
    let (a4, _) = renderOffline([(69, 1.0, 0.1, 0)], seconds: 2.2)
    let p = Double(peak(a4))
    // the attack: where the 1 ms envelope peaks
    var envPeakAt = 0.0, envPeak = 0.0
    var t = 0.1
    while t < 0.6 { let e = rms(a4, t, t + 0.001); if e > envPeak { envPeak = e; envPeakAt = t - 0.1 }; t += 0.001 }
    check("one note peaks at \(f1(db(p))) dBFS (about -12, never loud)", db(p) > -14.5 && db(p) < -10.5)
    check("a quick hammer attack: the sound peaks \(f1(envPeakAt * 1000)) ms after the strike", envPeakAt >= 0.001 && envPeakAt <= 0.015)
    let e1 = rms(a4, 0.12, 0.2), e2 = rms(a4, 0.5, 0.6), e3 = rms(a4, 1.2, 1.3)
    check("it decays: \(f1(db(e1))) -> \(f1(db(e2))) -> \(f1(db(e3))) dBFS (0.1, 0.5, 1.2 s)", e1 > e2 * 1.8 && e2 > e3 * 2.5 && db(e3) - db(envPeak) < -22)
    let tail = Double(peak(Array(a4[Int(1.75 * SR)..<a4.count])))
    check("and is gone by 1.7 s (the voice ends at 1.6 s with a 0.2 s fade, no click)", tail < 1e-3, "(tail peak \(String(format: "%.1e", tail)))")
    var jump: Float = 0
    for i in 1..<a4.count { jump = max(jump, abs(a4[i] - a4[i - 1])) }
    check("no clicks: the biggest sample-to-sample step is small", jump < 0.12, "(\(String(format: "%.3f", jump)))")
    let mean = a4.reduce(0.0) { $0 + Double($1) } / Double(a4.count)
    check("no DC: mean \(String(format: "%.1e", mean))", abs(mean) < 2e-4)
    let fBest = stride(from: 400.0, through: 480.0, by: 0.5).max { goertzel(a4, 0.15, 0.65, freq: $0) < goertzel(a4, 0.15, 0.65, freq: $1) }!
    check("it is an A4: strongest at \(f1(fBest)) Hz", abs(fBest - 440) <= 1.5)
    let h2 = goertzel(a4, 0.12, 0.4, freq: 880 * (1 + 0.0004 * 4).squareRoot()), h1 = goertzel(a4, 0.12, 0.4, freq: 440 * (1.0004).squareRoot())
    let h2late = goertzel(a4, 0.9, 1.2, freq: 880 * (1 + 0.0004 * 4).squareRoot()), h1late = goertzel(a4, 0.9, 1.2, freq: 440 * (1.0004).squareRoot())
    check("bright at first, mellow later (2nd harmonic vs fundamental: \(f1(db(h2 / h1))) dB -> \(f1(db(h2late / h1late))) dB)", h2 / h1 > h2late / h1late * 1.5)

    // softer = quieter and darker
    let (soft, _) = renderOffline([(69, 0.4, 0.1, 0)], seconds: 0.8)
    check("a softer note is quieter (\(f1(db(Double(peak(soft))))) dBFS at velocity 0.4)", Double(peak(soft)) < p * 0.55)

    // ten keys at once, full velocity, low to high: the limiter holds the mix
    let chord = [48, 52, 55, 60, 64, 67, 72, 76, 79, 84].map { (midi: $0, vel: Float(1), at: 0.05, length: 0.0) }
    let (big, _) = renderOffline(chord, seconds: 1.0)
    let bp = Double(peak(big))
    check("ten keys at once: \(f1(db(bp))) dBFS, held under -6 (no clipping)", bp <= Double(PianoVoices.ceiling) + 1e-4 && big.allSatisfy { $0.isFinite })
    // fast playing: 30 notes 50 ms apart: never more than 16 voices, nothing breaks
    var run: [(midi: Int, vel: Float, at: Double, length: Double)] = []
    for k in 0..<30 { run.append((midi: 48 + (k * 5) % 36, vel: Float(0.85), at: 0.05 + Double(k) * 0.05, length: 0.0)) }
    let (fast, most) = renderOffline(run, seconds: 3.4)
    check("30 notes 50 ms apart: at most 16 voices (\(most)), all finite, quiet again after", most <= 16 && most >= 12
          && fast.allSatisfy { $0.isFinite } && peak(Array(fast[Int(3.3 * SR)...])) < 1e-3)
    // sample-accurate timing: a note scheduled at 0.6 s starts exactly at sample 28 800 (mid-buffer)
    let (timed, _) = renderOffline([(60, 0.8, 0.1, 0.05), (67, 0.8, 0.6, 0.05)], seconds: 0.9)
    let start2 = (Int(0.45 * SR)..<timed.count).first { abs(timed[$0]) > 1e-6 && abs(timed[$0]) > abs(timed[$0 - 1]) } ?? -1
    check("a demo's note starts on its exact sample (28 800, mid-buffer)", abs(start2 - 28_800) <= 2, "(\(start2))")
    check("a held (damped) demo note ends early: silent between the notes", peak(Array(timed[Int(0.42 * SR)..<Int(0.598 * SR)])) < 2e-3)
    // a note that arrives far too late (the engine was slow to start) is dropped, not played out of time
    let (late, _) = renderOffline([(60, 1, -0.5, 0)], seconds: 0.5)
    check("a note 0.5 s late is dropped", peak(late) < 1e-6)
    // cancel: scheduled notes not yet sounding are dropped; the sounding one rings on
    let (cut, _) = renderOffline([(60, 1, 0.05, 0), (64, 1, 0.6, 0), (67, 1, 0.9, 0)], seconds: 1.2, during: { v, t in
        if t >= 0.3 && t < 0.3 + 512 / SR { v.post([PianoVoices.Event(kind: .cancel)]) } })
    // what the voices cost the audio thread: 16 sounding at once, the worst case
    var heavy: [(midi: Int, vel: Float, at: Double, length: Double)] = []
    for k in 0..<16 { heavy.append((midi: 48 + k * 2, vel: Float(0.85), at: 0.0, length: 0.0)) }
    let c0 = CFAbsoluteTimeGetCurrent()
    _ = renderOffline(heavy, seconds: 1.5)
    let cost = (CFAbsoluteTimeGetCurrent() - c0) / 1.5 * 100
    // preview.sh compiles without -O, which makes this tight loop many times slower than in the app (built -O)
    print(String(format: "  the voices cost %.1f%% of a core with all 16 sounding, in this unoptimised preview build (the app is built -O)", cost))
    check("the voices render faster than real time even unoptimised", cost < 100)
    check("cancel: the scheduled notes never sound, the one sounding rings on", goertzel(cut, 0.65, 1.15, freq: 329.6 * (1.0004).squareRoot()) < 0.05 * goertzel(cut, 0.1, 0.25, freq: 261.6 * (1.0004).squareRoot())
          && rms(cut, 0.32, 0.4) > 1e-3)
}

// ============================================================ 7. the engine: only while open, never a crash
print("\nthe audio engine:")
do {
    let s = PianoSynth()
    var events: [String] = []
    s.onEvent = { events.append($0) }
    s.outputAvailable = { false }
    s.start(); s.settle()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    s.play(60, velocity: 0.8)
    check("no output device: no engine, a log line, and playing does not crash", !s.isRunning && events == ["no sound: no output device"], "\(events)")
    s.stop(); s.settle()

    let hasOutput = CoreAudioProps.defaultDevice(output: true) != kAudioObjectUnknown
    let r = Rig(engine: true)
    check("closed (paused): no engine", !r.view.synth.isRunning)
    r.view.paused = false
    r.view.synth.settle()
    let running = r.view.synth.isRunning
    if hasOutput {
        check("open: the engine runs (this Mac's output; nothing is played)", running)
    } else {
        print("  (no output device on this Mac: the engine cannot be shown running; the no-output path is checked above)")
    }
    r.view.paused = true
    r.view.synth.settle()
    check("paused: the engine is stopped and let go", !r.view.synth.isRunning && !r.view.synth.wanted)
    r.view.paused = false; r.view.synth.settle()
    let again = r.view.synth.isRunning
    r.view.paused = true; r.view.synth.settle()
    check("open again, close again: it follows", (!hasOutput || again) && !r.view.synth.isRunning)
}

// ============================================================ 8. nothing pokes out of the bar
print("\ninside the bar:")
func highestPixel(_ body: () -> Void, width: CGFloat = 60, pad: CGFloat = 20) -> CGFloat {
    let sc: CGFloat = 2
    let (rep, g) = newSheet(Int(width * sc), Int((30 + pad) * sc))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    drawTopDown(g, origin: .zero, scale: sc, height: 30 + pad) {
        NSGraphicsContext.current!.cgContext.translateBy(x: 0, y: pad)
        body()
    }
    NSGraphicsContext.restoreGraphicsState()
    let data = rep.bitmapData!
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 40 { return CGFloat(y) / sc - pad }
    }
    return 99
}
do {
    let kb = PianoKeyboard(width: 988)
    let s = PianoScene()
    var top: CGFloat = 99
    for k in 0..<30 {
        let t = Double(k) / 30
        s.press(60, at: 0, hold: 0.1); s.tapMug(at: 0.0)
        let pose = s.mugPose(at: t)
        top = min(top, highestPixel({ MascotArt.draw(pose, feet: CGPoint(x: 30, y: PianoArt.mugFeet(kb).y), height: PianoArt.mugHeight) }))
    }
    Wardrobe.current = .gradCap
    let capTop = highestPixel({ var p = MascotPose(); p.outfit = .gradCap; p.lift = 3.4; MascotArt.draw(p, feet: CGPoint(x: 30, y: PianoArt.mugFeet(kb).y), height: PianoArt.mugHeight) })
    Wardrobe.current = .none
    check("the mug (hopping, tapped, steam) stays under the bar's top edge", top >= 0, "(highest pixel \(f1(Double(top))) pt from the top)")
    check("...in her tallest outfit too (graduation cap)", capTop >= 0, "(\(f1(Double(capTop))) pt)")
    var noteTop: CGFloat = 99
    for black in [false, true] {
        for k in 0..<12 {
            let u = Double(k) / 12
            let y: CGFloat = black ? 15.5 + (9.5 - 15.5) * CGFloat(1 - (1 - u) * (1 - u)) : 25 + (9.5 - 25) * CGFloat(1 - (1 - u) * (1 - u))
            for beamed in [false, true] {
                noteTop = min(noteTop, highestPixel({ PianoArt.drawNote(at: CGPoint(x: 30, y: y), scale: 1, beamed: beamed, color: .red, outline: .white, alpha: 1) }))
            }
        }
    }
    check("the floating notes stay under the top edge", noteTop >= 0, "(highest \(f1(Double(noteTop))) pt)")
    // a floating note stays over its own key (its column), so it never sits on a neighbour
    var worst: CGFloat = 0
    for m in kb.low...kb.high {
        let c = kb.column(m)!, x = kb.centerX(m)
        worst = max(worst, max(c.lowerBound - (x - 4.5), (x + 5.5) - c.upperBound))
    }
    check("a floating note (with its sway) stays over its key's top", worst <= 0.5, "(worst overhang \(f1(Double(worst))) pt)")
}

// ============================================================ 9. both hosts, and a frame's cost
print("\nhosts and cost:")
func busy(_ width: CGFloat) -> Rig {
    let r = Rig(width: width); r.view.paused = false
    r.view.startDemo(0, at: r.clock); r.run(2.35)
    r.view.touchDown([(x: r.kb.centerX(72), id: AnyHashable(1)), (x: r.kb.centerX(76), id: AnyHashable(2)), (x: r.kb.centerX(79), id: AnyHashable(3))])
    r.run(0.12)
    return r
}
do {
    var worst = 0.0, apart = 999.0
    for (w, setup) in [(988.0, 0), (572.0, 1), (988.0, 2), (572.0, 2)] as [(CGFloat, Int)] {
        let r = setup == 2 ? busy(w) : Rig(width: w)
        if setup == 1 { r.view.paused = false; r.tapKey(61); r.run(0.2) }
        let a = r.pixels(flipped: false), b = r.pixels(flipped: true)
        worst = max(worst, meanDiff(a, b))
        let (fl, fg) = newSheet(b.pixelsWide, b.pixelsHigh)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = fg
        fg.cgContext.translateBy(x: 0, y: CGFloat(b.pixelsHigh)); fg.cgContext.scaleBy(x: 1, y: -1)
        fg.cgContext.draw(b.cgImage!, in: CGRect(x: 0, y: 0, width: b.pixelsWide, height: b.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        apart = min(apart, meanDiff(b, fl))
    }
    check("the same picture on a bottom-up and a top-down host", worst < 0.5,
          String(format: "(worst mean difference %.4f / 255; upside down would be %.1f)", worst, apart))
    // the cached keyboard is the same picture as drawing every key
    let r = Rig(); r.view.paused = false
    let cached = r.pixels()
    let (vec, vg) = newSheet(cached.pixelsWide, cached.pixelsHigh)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = vg
    drawTopDown(vg, origin: .zero, scale: 2, height: 30) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 988, height: 30).fill()
        PianoArt.drawKeyboardVector(r.kb)
        GameMenuArt.drawBack(in: NSRect(x: 0, y: 0, width: 28, height: 30))
        PianoArt.drawChip(r.view.scene, r.kb, at: r.clock)
        PianoArt.drawMug(r.view.scene, r.kb, at: r.clock)
    }
    NSGraphicsContext.restoreGraphicsState()
    check("the cached keyboard image is the same picture as the keys drawn one by one", meanDiff(cached, vec) < 0.3,
          String(format: "(mean difference %.4f / 255)", meanDiff(cached, vec)))

    // FULL RESOLUTION: the cache built through a context that reports 1x (as the real bar's can: v1.41.1's Two Cities
    // came out pixelated that way) is still made at 2 pixels a point, and drawn back at its point size
    PianoArt.dropCachedKeyboard()
    let one = r.pixels(scale: 1)
    let made = PianoArt.cachedKeyboard
    let pw = made?.image.width ?? 0, ph = made?.image.height ?? 0
    check("the keyboard cache, built through a 1x context, is still 2x: \(pw) x \(ph) px for 988 x 30 pt",
          made != nil && made!.width == 988 && made!.scale >= 2 && CGFloat(pw) >= 2 * 988 && CGFloat(ph) >= 2 * PianoKeyboard.height,
          "(scale \(f1(Double(made?.scale ?? 0))), \(f2(Double(pw) / 988)) px a point)")
    // ...and drawn back at its point size: that 1x frame is the 2x frame resampled in place (compared with the 2x frame
    // averaged over each 2x2 block). In place: of every sideways offset from -2 to +2 px, 0 matches best, at the left
    // end and at the right end alike (a stretched image would drift toward one end). (.high is a sharper filter than a
    // plain average: the few levels left over are its own, on the key edges.)
    let down = halve(r.pixels())
    let halfW = one.pixelsWide / 2
    func best(_ cols: Range<Int>) -> (dx: Int, at0: Double, near: Double) {
        let d = (-2...2).map { (dx: $0, v: shiftedDiff(one, down, dx: $0, columns: cols)) }
        return (d.min { $0.v < $1.v }!.dx, d.first { $0.dx == 0 }!.v, d.filter { $0.dx != 0 }.map(\.v).min()!)
    }
    let leftEnd = best(4..<(halfW - 4)), rightEnd = best((halfW + 4)..<(one.pixelsWide - 4))
    check("...and drawn back at its point size, in place: a 1x frame from it lines up with the 2x frame at both ends (best offset 0 px)",
          leftEnd.dx == 0 && rightEnd.dx == 0 && max(leftEnd.at0, rightEnd.at0) < 4,
          String(format: "(left half %.2f / 255 in place vs %.2f a pixel off; right half %.2f vs %.2f)", leftEnd.at0, leftEnd.near, rightEnd.at0, rightEnd.near))
    // the scale: never under 2; the window's backing scale or the context's own scale when they ask for more
    let (_, c1) = newSheet(10, 10)
    let ctx1 = c1.cgContext
    let at1 = PianoArt.cacheScale(for: ctx1, backingScale: 0), at1win2 = PianoArt.cacheScale(for: ctx1, backingScale: 2), at1win3 = PianoArt.cacheScale(for: ctx1, backingScale: 3)
    ctx1.scaleBy(x: 3, y: -3)
    let at3 = PianoArt.cacheScale(for: ctx1, backingScale: 1)
    check("cache scale = max(2, window, context): a 1x context -> 2; a 2x window -> 2; a 3x window -> 3; a 3x (flipped) context -> 3",
          at1 == 2 && at1win2 == 2 && at1win3 == 3 && at3 == 3, "(\(at1), \(at1win2), \(at1win3), \(at3))")
    // back to the bar's 2x for the rest
    _ = r.pixels()
    check("drawn at 2x again: the cache stays 2x (one image, not rebuilt every frame)", PianoArt.cachedKeyboard?.scale == 2 && PianoArt.cachedKeyboard?.image.width == 1976)

    for w in [988, 572] as [CGFloat] {
        let b = busy(w)
        let (_, g) = newSheet(Int(w * 2), 60)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        let n = 200, t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { drawTopDown(g, origin: .zero, scale: 2, height: 30) { b.view.draw(b.view.bounds) } }
        NSGraphicsContext.restoreGraphicsState()
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1000
        print(String(format: "  frame cost at %d pt (a demo + a chord + floating notes), 2x bitmap: %.2f ms -> %.1f%% of a core at 60 fps, only while something moves",
                     Int(w), ms, ms * 60 / 10))
        check("cheap enough at \(Int(w)) pt (under 2 ms a frame)", ms < 2)
    }
    // the way the bar draws: a layer-backed window
    func measureWindow(_ width: CGFloat, _ prep: (Rig) -> Void) -> (Double, Double) {
        let r = Rig(width: width); r.view.paused = false
        prep(r)
        let v = r.view
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: width, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        root.wantsLayer = true
        win.contentView = root
        v.frame = root.bounds
        root.addSubview(v)
        win.orderFrontRegardless()
        v.needsDisplay = true; v.displayIfNeeded(); CATransaction.flush()
        var times: [Double] = []
        for _ in 0..<40 {
            v.needsDisplay = true
            let t0 = CACurrentMediaTime()
            v.displayIfNeeded()
            CATransaction.flush()
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        times.sort()
        win.orderOut(nil)
        v.removeFromSuperview()
        r.view.paused = true
        return (times[times.count / 2], times.last!)
    }
    for (w, name, prep) in [(988.0, "idle", { (_: Rig) in }), (988.0, "demo + chord", { (r: Rig) in r.view.startDemo(0, at: r.clock); r.run(2.35); r.tapKey(72) }),
                            (572.0, "demo + chord", { (r: Rig) in r.view.startDemo(song("Dabke"), at: r.clock); r.run(3.1); r.tapKey(74) })] as [(CGFloat, String, (Rig) -> Void)] {
        let (med, worst) = measureWindow(w, prep)
        print(String(format: "  layer-backed window, %d pt, %@: median %.2f ms, worst %.2f ms -> %.1f%% of a core at 60 fps",
                     Int(w), name as NSString, med, worst, med * 60 / 10))
        check("through a layer-backed window at \(Int(w)) pt (\(name)): a frame well under the 60 fps budget (16.7 ms)", med < 4)
    }
}

// ============================================================ 10. stills at real size, a GIF, the demos as sound
print("\nstills, GIF and sound:")
func stateRig(_ width: CGFloat, _ state: String) -> Rig {
    let r = Rig(width: width); r.view.paused = false
    switch state {
    case "chord":
        r.view.touchDown([(x: r.kb.centerX(60), id: AnyHashable(1)), (x: r.kb.centerX(64), id: AnyHashable(2)), (x: r.kb.centerX(67), id: AnyHashable(3))])
        r.run(0.1); r.tapKey(70); r.run(0.25)
    case "demo":
        r.view.release(atX: r.kb.chip.midX); r.run(2.6)
    case "dabke":
        r.view.startDemo(song("Dabke"), at: r.clock); r.run(3.25)
    case "mug":
        r.tapKey(61); r.run(0.05); r.view.release(atX: r.kb.mug.midX); r.run(0.22)
    default:
        // "play:<song>@<seconds in>": that song playing; "offer:<song>": at rest, the chip offering that song next
        if state.hasPrefix("play:") {
            let parts = state.dropFirst(5).split(separator: "@")
            r.view.startDemo(song(String(parts[0])), at: r.clock); r.run(Double(parts[1])!)
        } else if state.hasPrefix("offer:") {
            let i = song(String(state.dropFirst(6)))
            r.view.scene.startDemo((i + PianoSong.all.count - 1) % PianoSong.all.count, at: r.clock); r.view.scene.stopDemo()
        }
    }
    return r
}
do {
    let first = PianoSong.all[0].name
    let shots: [(String, CGFloat, String)] = [
        ("988 pt  idle: C3-C6, the song chip offers \(first)", 988, "idle"),
        ("988 pt  a chord (C E G) and a B-flat: warm glow, notes floating up, the mug bobbing", 988, "chord"),
        ("988 pt  the first demo playing (\(first): Mozart's 40th), the chip shows its name and progress", 988, "demo"),
        ("988 pt  Zourouni playing", 988, "play:Zourouni@3.1"),
        ("988 pt  Lamma Bada playing (10/8)", 988, "play:Lamma Bada@4.2"),
        ("988 pt  the national anthem playing: a two-line name on the chip", 988, "play:Koullouna lil Watan@6.3"),
        ("988 pt  at rest, the chip offering Salma Ya Salama next (two lines)", 988, "offer:Salma Ya Salama"),
        ("988 pt  the dabke in Hijaz", 988, "dabke"),
        ("572 pt  idle: C4-C6", 572, "idle"),
        ("572 pt  a chord", 572, "chord"),
        ("572 pt  the demo playing", 572, "demo"),
        ("572 pt  Ala Dal’ouna playing", 572, "play:Ala Dal’ouna@2.2"),
        ("572 pt  the anthem playing", 572, "play:Koullouna lil Watan@12.5"),
        ("572 pt  a tap on the mug: a hop and sparkles", 572, "mug"),
    ]
    // real 2x pixels, unmagnified
    let rowH: CGFloat = 60 + 34
    let (rep, g) = newSheet(Int(988 * 2) + 40, Int(rowH * CGFloat(shots.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (i, s) in shots.enumerated() {
        let y0 = CGFloat(rep.pixelsHigh) - CGFloat(i + 1) * rowH
        label(s.0, 20, y0 + 64, size: 18)
        let img = stateRig(s.1, s.2).pixels()
        g.cgContext.draw(img.cgImage!, in: CGRect(x: 20, y: y0, width: CGFloat(img.pixelsWide), height: 60))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath)

    // close-ups: real 2x pixels magnified 4x, nearest neighbour
    let crops: [(String, CGFloat, String, CGFloat, CGFloat)] = [
        ("988 pt, left end: the ‹, the chip, C3...", 988, "chord", 0, 330), ("988 pt, the chord lit (C4 E4 G4, B-flat 4)", 988, "chord", 420, 320),
        ("988 pt, the right end: C6 and the mug", 988, "chord", 988 - 250, 250), ("572 pt, the demo, left end", 572, "demo", 0, 330),
        ("988 pt, the anthem playing: its name on two lines", 988, "play:Koullouna lil Watan@6.3", 0, 330),
        ("988 pt, at rest offering Salma Ya Salama", 988, "offer:Salma Ya Salama", 0, 330),
        ("572 pt, Ya Ana Ya Ana playing", 572, "play:Ya Ana Ya Ana@5.0", 0, 330),
        ("572 pt, the mug tapped", 572, "mug", 572 - 250, 250)]
    let zoom: CGFloat = 4
    let cw = crops.map { $0.4 }.max()! * 2 * zoom
    let zh = 60 * zoom + 34
    let (zrep, zg) = newSheet(Int(cw) + 40, Int(zh * CGFloat(crops.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = zg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: zrep.pixelsWide, height: zrep.pixelsHigh).fill()
    zg.cgContext.interpolationQuality = .none
    for (i, c) in crops.enumerated() {
        let y0 = CGFloat(zrep.pixelsHigh) - CGFloat(i + 1) * zh
        label(c.0, 20, y0 + 60 * zoom + 6, size: 18)
        let img = stateRig(c.1, c.2).pixels().cgImage!.cropping(to: CGRect(x: c.3 * 2, y: 0, width: c.4 * 2, height: 60))!
        zg.cgContext.draw(img, in: CGRect(x: 20, y: y0, width: c.4 * 2 * zoom, height: 60 * zoom))
    }
    NSGraphicsContext.restoreGraphicsState()
    save(zrep, path("zoom"))

    // every song's chip: at rest offering it, and halfway through playing it; real 2x pixels magnified 3x
    let chipCrop: CGFloat = 120, cz: CGFloat = 3
    let cellW = chipCrop * 2 * cz + 30, cellH = 60 * cz + 30
    let (crep, cg) = newSheet(Int(cellW * 2) + 20, Int(cellH * CGFloat(PianoSong.all.count)) + 10)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = cg
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: crep.pixelsWide, height: crep.pixelsHigh).fill()
    cg.cgContext.interpolationQuality = .none
    for (i, sg) in PianoSong.all.enumerated() {
        let y0 = CGFloat(crep.pixelsHigh) - CGFloat(i + 1) * cellH
        for (k, st) in ["offer:\(sg.name)", "play:\(sg.name)@\(f2(sg.length / 2))"].enumerated() {
            label("\(sg.name): \(k == 0 ? "offered" : "playing")", 10 + CGFloat(k) * cellW, y0 + 60 * cz + 4, size: 15)
            let img = stateRig(988, st).pixels().cgImage!.cropping(to: CGRect(x: 0, y: 0, width: chipCrop * 2, height: 60))!
            cg.cgContext.draw(img, in: CGRect(x: 10 + CGFloat(k) * cellW, y: y0, width: chipCrop * 2 * cz, height: 60 * cz))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(crep, path("chips"))

    // a GIF of the demo, real 2x pixels: the view ticks at its own 60 fps, the GIF keeps every second frame (30 fps:
    // GIF delays are whole hundredths, and viewers slow anything faster): the first song from the chip tap (12 s of it),
    // then she plays herself, which stops it, until the mug is at rest
    let r = Rig(); r.view.paused = false
    var frames: [CGImage] = [r.pixels().cgImage!]
    var tickCount = 0
    func frame() {
        r.clock += 1.0 / PianoView.fps; r.view.tick(); tickCount += 1
        if tickCount % 2 == 0 { frames.append(r.pixels().cgImage!) }
    }
    r.view.release(atX: r.kb.chip.midX)
    while r.view.isTicking && frames.count < 30 * 12 { frame() }
    // then she plays a little herself
    for (k, m) in [72, 76, 79, 84, 79, 76, 72].enumerated() {
        if k == 3 { r.view.touchDown([(x: r.kb.centerX(60), id: AnyHashable(9)), (x: r.kb.centerX(64), id: AnyHashable(8)), (x: r.kb.centerX(67), id: AnyHashable(7))]) }
        r.tapKey(m)
        for _ in 0..<12 { frame() }
    }
    while r.view.isTicking { frame() }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path("demo", "gif")) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1.0 / 30]] as CFDictionary) }
    check("GIF of the demo written", CGImageDestinationFinalize(dest), "(\(frames.count) frames)")

    // the demos as sound, through the same voices and the same scheduling as on the bar
    func writeWAV(_ samples: [Float], to file: String) {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples.count * 2)); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(SR)); u32(UInt32(SR) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(samples.count * 2))
        for s in samples { u16(UInt16(bitPattern: Int16(max(-1, min(1, s)) * 32767))) }
        try! d.write(to: URL(fileURLWithPath: file))
    }
    var all: [Float] = []
    for s in PianoSong.all {
        let (wav, _) = renderOffline(s.notes.map { (midi: $0.midi, vel: $0.velocity, at: 0.15 + $0.t, length: $0.length) }, seconds: s.length + 1.6)
        let file = path(slug(s.name), "wav")
        writeWAV(wav, to: file)
        all += wav
        check("\(s.name) as sound: \(f1(Double(wav.count) / SR)) s, peak \(f1(db(Double(peak(wav))))) dBFS, \(file.split(separator: "/").last!)",
              peak(wav) < PianoVoices.ceiling + 1e-4 && db(Double(peak(wav))) > -18)
    }
    writeWAV(all, to: path("all-demos", "wav"))
}

print("\n" + (failures == 0 ? "ALL CHECKS PASS" : "\(failures) CHECK(S) FAILED") + "\nwrote \(outPath), -zoom.png, -chips.png, -demo.gif and every song as .wav")
if failures > 0 { exit(1) }
