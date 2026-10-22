import Cocoa
import ImageIO
import UniformTypeIdentifiers
_ = NSApplication.shared

// The mug's tricks (v1.24), offscreen: her own black headphones, the focus guardian's side-eye, blowing on the
// coffee (and the invitation), the coffee-cup fortune, and the typing reactions. Stills of every effect at the size
// the bar really shows them (also with a hat on), the flip sequence, GIFs of the fortune and of typing; then the
// checks: nothing pokes out of the bar, both hosts agree, and the timeline in simulated time (fortune only on the
// first tap of a break, no repeated fortune until the deck is used up, the invitation's timing, the redraw budget,
// and that the automatic headphones never touch the outfit she picked).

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
func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
}
func P(_ o: MugOutfit = .none, _ f: (inout MascotPose) -> Void = { _ in }) -> MascotPose { var p = MascotPose(); p.outfit = o; f(&p); return p }
func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}
func writeGIF(_ frames: [CGImage], fps: Double, to path: String) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
    for f in frames { CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: 1 / fps]] as CFDictionary) }
    CGImageDestinationFinalize(dest)
    print("wrote \(path) (\(frames.count) frames)")
}

let outPath = CommandLine.arguments[1]
func path(_ suffix: String, _ ext: String = "png") -> String { outPath.replacingOccurrences(of: ".png", with: "-\(suffix).\(ext)") }
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok   " : "FAIL ")\(name) \(detail)")
    if !ok { failures += 1 }
}

// ------------------------------------------------------------------ the effects, as poses
struct Effect { let name: String; let pose: MascotPose }
let hat = MugOutfit.scrubCap
let effects: [Effect] = [
    Effect(name: "plain", pose: P()),
    Effect(name: "headphones", pose: P { $0.headphones = true }),
    Effect(name: "headphones + glasses", pose: P(.glasses) { $0.headphones = true }),
    Effect(name: "headphones + scrub cap", pose: P(.scrubCap) { $0.headphones = true }),
    Effect(name: "headphones + surgeon", pose: P(.surgeon) { $0.headphones = true }),
    Effect(name: "headphones + stethoscope", pose: P(.stethoscope) { $0.headphones = true }),
    Effect(name: "headphones (grad cap off)", pose: P(.gradCap) { $0.headphones = true }),
    Effect(name: "headphones (pink pair off)", pose: P(.headphones) { $0.headphones = true }),
    Effect(name: "side-eye, arm up", pose: P { $0.mood = .suspicious; $0.wristTap = 0.3 }),
    Effect(name: "side-eye, tapping", pose: P { $0.mood = .suspicious; $0.wristTap = 0.25 }),
    Effect(name: "side-eye, between taps", pose: P { $0.mood = .suspicious; $0.wristTap = 0.4 }),
    Effect(name: "side-eye, grad cap", pose: P(.gradCap) { $0.mood = .suspicious; $0.wristTap = 0.25 }),
    Effect(name: "invitation: wind 1", pose: P { $0.windHint = 0 }),
    Effect(name: "invitation: wind 2", pose: P { $0.windHint = 1 }),
    Effect(name: "invitation: wind 3", pose: P { $0.windHint = 2 }),
    Effect(name: "blown: bending", pose: P { $0.mood = .squint; $0.gust = 0.25; $0.jitter = 0.5 }),
    Effect(name: "blown: torn away", pose: P { $0.mood = .squint; $0.gust = 0.6; $0.jitter = -0.4 }),
    Effect(name: "blown: hat flutters", pose: P(hat) { $0.mood = .squint; $0.hatTilt = 0.14; $0.jitter = 0.5 }),
    Effect(name: "blown: grad cap", pose: P(.gradCap) { $0.mood = .squint; $0.hatTilt = 0.14 }),
    Effect(name: "fortune: hat pops off", pose: P(hat) { $0.mood = .happy; $0.hatOff = 0.5; $0.lift = 1 }),
    Effect(name: "fortune: flipping", pose: P { $0.mood = .happy; $0.flip = .pi / 2; $0.lift = 3; $0.saucer = 0.8 }),
    Effect(name: "fortune: upside down", pose: P { $0.mood = .happy; $0.flip = .pi; $0.saucer = 1; $0.dots = 2 }),
    Effect(name: "fortune: upside down, 3 dots", pose: P(.glasses) { $0.mood = .happy; $0.flip = .pi; $0.saucer = 1; $0.dots = 3 }),
    Effect(name: "typing: puffs", pose: P { $0.puffs = [SteamPuff(age: 0.05, side: -1), SteamPuff(age: 0.2, side: 1), SteamPuff(age: 0.4, side: -1)] }),
    Effect(name: "typing: puffs under a hat", pose: P(hat) { $0.puffs = [SteamPuff(age: 0.1, side: -1), SteamPuff(age: 0.3, side: 1)] }),
    Effect(name: "on fire", pose: P { $0.mood = .excited; $0.fire = 1 }),
    Effect(name: "on fire, flicker", pose: P { $0.mood = .excited; $0.fire = 1; $0.flicker = 1 }),
    Effect(name: "on fire, cooling", pose: P { $0.mood = .excited; $0.fire = 0.35; $0.flicker = 2 }),
    Effect(name: "on fire, grad cap", pose: P(.gradCap) { $0.mood = .excited; $0.fire = 1 }),
    Effect(name: "backspaces: wince", pose: P { $0.mood = .wince; $0.squash = 0.3 }),
    Effect(name: "copy: wink", pose: P { $0.mood = .wink }),
    Effect(name: "paste: clone pops", pose: P { $0.clone = 0.18; $0.cloneSide = 1 }),
    Effect(name: "paste: clone, left", pose: P(.glasses) { $0.clone = 0.4; $0.cloneSide = -1 }),
    Effect(name: "caps lock: shouting", pose: P { $0.mood = .shouting }),
    Effect(name: "caps lock + grad cap", pose: P(.gradCap) { $0.mood = .shouting }),
]

// ------------------------------------------------------------ 1. the sheet, big
do {
    let s: CGFloat = 4, cw: CGFloat = 60, ch: CGFloat = 30, cols = 5
    let rows = (effects.count + cols - 1) / cols
    let W = Int(CGFloat(cols) * (cw * s + 12) + 12), H = Int(CGFloat(rows) * (ch * s + 34) + 12)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, e) in effects.enumerated() {
        let ox = 12 + CGFloat(i % cols) * (cw * s + 12)
        let oy = CGFloat(H) - CGFloat(i / cols + 1) * (ch * s + 34)
        label(e.name, ox, oy + ch * s + 6)
        drawTopDown(g, origin: CGPoint(x: ox, y: oy), scale: s, height: ch) {
            Palette.track.setFill(); NSRect(x: 0, y: 0, width: cw, height: ch).fill()
            Palette.accent.setFill(); NSRect(x: 0, y: 0, width: cw / 2, height: ch).fill()
            MascotArt.draw(e.pose, feet: CGPoint(x: cw / 2, y: ch - 4.5), height: 17)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, outPath)
}

// --------------------------------- 2. on the bar as the Touch Bar shows it (2x pixels, magnified 3x for the eye)
var keepAlive: [PomodoroEngine] = []
func makeBar(_ phase: PomodoroEngine.Phase, _ progress: Double, _ pose: MascotPose) -> PomodoroView {
    let e = PomodoroEngine()
    if phase == .work { e.start(.work, at: Date().addingTimeInterval(-progress * e.workLength)) }
    if phase == .rest { e.start(.rest, at: Date().addingTimeInterval(-progress * e.restLength)) }
    keepAlive.append(e)
    let v = PomodoroView()
    v.frame = NSRect(x: 0, y: 0, width: 330, height: 28)
    v.engine = e
    v.mascot.schedule = { _, _ in }
    v.mascot.frozenPose = pose
    return v
}
func barPixels(_ v: PomodoroView, flipped: Bool = true, scale: CGFloat = 2) -> NSBitmapImageRep {
    let (b, bg) = newSheet(Int(330 * scale), Int(28 * scale))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: scale, height: 28, flipped: flipped) {
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 330, height: 28).fill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 330, height: 28)).addClip()      // the real view clips to its bounds
        v.draw(v.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
func realSizeSheet(_ rows: [(String, PomodoroView)], show: CGFloat, to file: String) {
    let mag: CGFloat = 3, rowH = 28 * 2 * mag + 26, cols = 2
    let colW = show * 2 * mag + 20
    let W = Int(CGFloat(cols) * colW + 20), H = Int(rowH * CGFloat((rows.count + cols - 1) / cols) + 10)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    g.cgContext.interpolationQuality = .none
    for (i, r) in rows.enumerated() {
        let ox = 20 + CGFloat(i % cols) * colW, y0 = CGFloat(H) - CGFloat(i / cols + 1) * rowH
        label(r.0, ox, y0 + 28 * 2 * mag + 5, size: 12)
        if let crop = barPixels(r.1).cgImage?.cropping(to: CGRect(x: 0, y: 0, width: show * 2, height: 56)) {
            g.cgContext.draw(crop, in: CGRect(x: ox, y: y0, width: show * 2 * mag, height: 56 * mag))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, file)
}
do {
    var rows: [(String, PomodoroView)] = []
    for e in effects where e.name != "plain" {
        // where each one really happens: headphones and the invitation on the idle bar, the rest during focus
        let idle = e.name.hasPrefix("headphones") || e.name.hasPrefix("invitation") || e.name.hasPrefix("blown")
        let brk = e.name.hasPrefix("fortune")
        rows.append((e.name, idle ? makeBar(.idle, 0, e.pose) : (brk ? makeBar(.rest, 0.1, e.pose) : makeBar(.work, 0.3, e.pose))))
    }
    realSizeSheet(rows, show: 140, to: path("bar"))
}

// ------------------------------------------------------------ simulated time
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
    func count(_ from: Date, _ to: Date) -> Int { changes.filter { $0 >= from && $0 < to }.count }
    func peak(from: Date, to: Date) -> Int {
        let c = changes.filter { $0 >= from && $0 < to }
        return c.map { s in c.filter { $0 >= s && $0 < s.addingTimeInterval(1) }.count }.max() ?? 0
    }
}
func wire(_ a: MascotAnimator, _ w: World, seed: UInt64) {
    var s = seed
    a.now = { w.t }
    a.schedule = { d, f in w.schedule(d, f) }
    a.random = { r in
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return r.lowerBound + (r.upperBound - r.lowerBound) * Double(s >> 11) / Double(1 << 53)
    }
}
func animator(_ w: World, seed: UInt64) -> MascotAnimator {
    let a = MascotAnimator()
    wire(a, w, seed: seed)
    a.onChange = { w.changes.append(w.t) }
    return a
}
/// A real PomodoroView on a simulated clock, the way main.swift builds it.
func liveBar(_ w: World, seed: UInt64, outfit: MugOutfit = .none) -> (PomodoroView, PomodoroEngine) {
    let e = PomodoroEngine(); keepAlive.append(e)
    e.now = { w.t }
    let v = PomodoroView(); v.frame = NSRect(x: 0, y: 0, width: 330, height: 28); v.engine = e
    v.now = { w.t }
    wire(v.mascot, w, seed: seed)
    v.mascot.onChange = { w.changes.append(w.t) }
    v.mascot.wear(outfit)
    return (v, e)
}
/// 2x pixels (what the bar really shows), magnified 2x with nearest-neighbour so a pixel stays a pixel.
/// A fortune deck kept in memory, so the preview never writes to anyone's preferences.
final class MemoryStore { var deck: [Int] = [] }
func memoryDeck(_ store: MemoryStore = MemoryStore(), random: @escaping (Int) -> Int) -> FortuneDeck {
    FortuneDeck(load: { store.deck }, save: { store.deck = $0 }, random: random)
}
func gifFrame(_ v: PomodoroView, x0: CGFloat = 0, width: CGFloat = 330) -> CGImage {
    let px = barPixels(v, scale: 2).cgImage!.cropping(to: CGRect(x: x0 * 2, y: 0, width: width * 2, height: 56))!
    let (rep, g) = newSheet(Int(width * 4), 112)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    g.cgContext.interpolationQuality = .none
    g.cgContext.draw(px, in: CGRect(x: 0, y: 0, width: width * 4, height: 112))
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

// ------------------------------------------------------------ 3. the fortune's flip, frame by frame
let flipTimes: [Double] = [0, 0.12, 0.22, 0.3, 0.38, 0.5, 0.7, 1.0, 1.4, 1.8, 2.1, 2.2, 2.3, 2.45, 2.6, 3.0]
func flipFrames(_ o: MugOutfit) -> [(Double, CGImage)] {
    let w = World(); let (v, e) = liveBar(w, seed: 21, outfit: o)
    e.start(.rest)
    v.fortunesEnabled = true
    v.deck = memoryDeck(random: { _ in 0 })
    _ = barPixels(v); w.run(for: 5)
    let t0 = w.t
    v.readFortune()
    return flipTimes.map { ft in
        w.run(for: t0.addingTimeInterval(ft).timeIntervalSince(w.t))
        return (ft, barPixels(v).cgImage!.cropping(to: CGRect(x: 0, y: 0, width: 46 * 2, height: 56))!)
    }
}
do {
    let rowsOut: [(String, [(Double, CGImage)])] = [("just coffee", flipFrames(.none)), ("scrub cap (it pops off)", flipFrames(.scrubCap)),
                                                    ("glasses", flipFrames(.glasses))]
    let mag: CGFloat = 3, cw: CGFloat = 46 * 2 * mag, ch: CGFloat = 56 * mag
    let W = Int(CGFloat(flipTimes.count) * (cw + 6) + 20), H = Int(CGFloat(rowsOut.count) * (ch + 46) + 10)
    let (rep, g) = newSheet(W, H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    NSColor(white: 0.06, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    g.cgContext.interpolationQuality = .none
    for (i, row) in rowsOut.enumerated() {
        let y0 = CGFloat(H) - CGFloat(i + 1) * (ch + 46)
        label(row.0, 10, y0 + ch + 24)
        for (j, f) in row.1.enumerated() {
            let ox = 10 + CGFloat(j) * (cw + 6)
            label(String(format: "%.2f s", f.0), ox, y0 + ch + 4, size: 11)
            g.cgContext.draw(f.1, in: CGRect(x: ox, y: y0, width: cw, height: ch))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    save(rep, path("flip"))
}

// ------------------------------------------------------------ 4. GIFs
let fps = 15.0
// a. the fortune: a session ends, the break invites her, she taps the mug, the reading, the fortune, a later tap
do {
    let w = World(); let (v, e) = liveBar(w, seed: 31, outfit: .scrubCap)
    v.fortunesEnabled = true
    v.deck = memoryDeck(random: { $0 / 3 })
    e.onPhaseEnd = { phase in if phase == .work { v.mascot.celebrate() } }
    e.start(.work, at: w.t.addingTimeInterval(-e.workLength + 1.0))
    _ = barPixels(v)
    var frames: [CGImage] = []
    var log: [String] = []
    let t0 = w.t
    for i in 0..<Int(19.5 * fps) {
        w.run(for: t0.addingTimeInterval(Double(i) / fps).timeIntervalSince(w.t))
        e.update()
        let at = w.t.timeIntervalSince(t0)
        if abs(at - 6.0) < 0.5 / fps { log.append("tap at 6.0 s: fortuneDue \(v.fortuneDue)"); if v.fortuneDue { v.readFortune() } }
        if abs(at - 17.0) < 0.5 / fps {      // a later tap in the same break: the wardrobe again
            log.append("tap at 17.0 s: fortuneDue \(v.fortuneDue)")
            if !v.fortuneDue { v.mascot.dressUp(.surgeon) }
        }
        frames.append(gifFrame(v))
    }
    writeGIF(frames, fps: fps, to: path("fortune", "gif"))
    print("  " + log.joined(separator: "; "))
}
// b. typing: a few keys, a fast streak (on fire), a burst of backspaces, copy, paste, caps lock
do {
    let w = World(); let (v, e) = liveBar(w, seed: 41)
    e.start(.work, at: w.t.addingTimeInterval(-0.45 * e.workLength))
    _ = barPixels(v); w.run(for: 2)
    let t0 = w.t
    var events: [(Double, () -> Void)] = []
    for k in 0..<16 { events.append((0.5 + Double(k) / 8, { v.mascot.keystroke() })) }                    // typing, 8 keys/s
    for k in 0..<56 { events.append((3.0 + Double(k) / 14, { v.mascot.keystroke(); if k >= 14 { v.mascot.onFire() } })) }   // fast
    events.append((8.6, { v.mascot.wince() }))
    events.append((9.8, { v.mascot.wink() }))
    events.append((11.0, { v.mascot.pasteClone() }))
    events.append((12.4, { v.mascot.capsLock = true }))
    for k in 0..<8 { events.append((12.6 + Double(k) / 6, { v.mascot.keystroke() })) }
    events.append((14.2, { v.mascot.capsLock = false }))
    events.sort { $0.0 < $1.0 }
    var frames: [CGImage] = []
    for i in 0..<Int(15.5 * fps) {
        let end = Double(i) / fps
        while let ev = events.first, ev.0 <= end {
            w.run(for: t0.addingTimeInterval(ev.0).timeIntervalSince(w.t)); ev.1(); events.removeFirst()
        }
        w.run(for: t0.addingTimeInterval(end).timeIntervalSince(w.t))
        frames.append(gifFrame(v, x0: 70, width: 170))
    }
    writeGIF(frames, fps: fps, to: path("typing", "gif"))
}
// c. the other moments: the invitation and a blow (just coffee, then a scrub cap), her headphones, the focus guardian
do {
    var frames: [CGImage] = []
    func film(_ v: PomodoroView, _ w: World, seconds: Double, x0: CGFloat = 0, width: CGFloat = 200, at: [(Double, () -> Void)]) {
        var events = at
        let t0 = w.t
        for i in 0..<Int(seconds * fps) {
            let end = Double(i) / fps
            while let ev = events.first, ev.0 <= end { w.run(for: t0.addingTimeInterval(ev.0).timeIntervalSince(w.t)); ev.1(); events.removeFirst() }
            w.run(for: t0.addingTimeInterval(end).timeIntervalSince(w.t))
            frames.append(gifFrame(v, x0: x0, width: width))
        }
    }
    do {
        let w = World(); let (v, _) = liveBar(w, seed: 51); v.mascot.invitesBlow = true
        _ = barPixels(v)
        film(v, w, seconds: 6.5, at: [(4.6, { v.mascot.blown(strength: 0.9) })])
    }
    do {
        let w = World(); let (v, _) = liveBar(w, seed: 52, outfit: .scrubCap); v.mascot.invitesBlow = true
        _ = barPixels(v)
        film(v, w, seconds: 4.5, at: [(2.0, { v.mascot.blown(strength: 1) })])
    }
    do {
        let w = World(); let (v, _) = liveBar(w, seed: 53, outfit: .glasses)
        _ = barPixels(v)
        film(v, w, seconds: 5, at: [(0.6, { v.mascot.headphonesConnected = true }), (3.6, { v.mascot.headphonesConnected = false })])
    }
    do {
        let w = World(); let (v, e) = liveBar(w, seed: 54)
        e.start(.work, at: w.t.addingTimeInterval(-0.5 * e.workLength))
        _ = barPixels(v); w.run(for: 1)
        film(v, w, seconds: 3.5, x0: 0, width: 330, at: [(0.5, { v.focusNudge() })])
    }
    // every segment the same width: pad the narrower ones on the right
    let wide = frames.map { $0.width }.max()!
    let padded: [CGImage] = frames.map { f in
        if f.width == wide { return f }
        let (rep, g) = newSheet(wide, f.height)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: wide, height: f.height).fill()
        g.cgContext.draw(f, in: CGRect(x: 0, y: 0, width: f.width, height: f.height))
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }
    writeGIF(padded, fps: fps, to: path("moments", "gif"))
}

// ------------------------------------------------------------------ 5. checks
print("\nchecks:")

// a. nothing pokes out further than the plain mug's steam, even at the top of a hop
func edges(_ draw: () -> Void, canvas: CGFloat = 90, sc: CGFloat = 4) -> (top: Double, bottom: Double, left: Double, right: Double) {
    let (b, bg) = newSheet(Int(canvas * sc), Int(canvas * sc))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = bg
    drawTopDown(bg, origin: .zero, scale: sc, height: canvas) { draw() }
    NSGraphicsContext.restoreGraphicsState()
    var top = Int.max, bottom = 0, left = Int.max, right = 0
    for y in 0..<b.pixelsHigh { for x in 0..<b.pixelsWide where b.bitmapData![y * b.bytesPerRow + x * 4 + 3] > 128 {
        top = min(top, y); bottom = max(bottom, y); left = min(left, x); right = max(right, x) } }
    return (Double(top) / Double(sc), Double(bottom + 1) / Double(sc), Double(left) / Double(sc), Double(right + 1) / Double(sc))
}
let feetAt = CGPoint(x: 45, y: 60)
do {
    let base = edges { MascotArt.draw(P { $0.lift = 3.2; $0.squash = -0.4; $0.mood = .excited }, feet: feetAt, height: 17) }
    var worst = -99.0, worstName = ""
    for e in effects where !e.name.hasPrefix("fortune") {
        for o in [e.pose.outfit] + (e.pose.outfit == .none ? MugOutfit.allCases.filter { $0 != .none } : []) {
            var p = e.pose
            p.outfit = o; p.lift = 3.2; p.squash = -0.4
            let m = edges { MascotArt.draw(p, feet: feetAt, height: 17) }
            if base.top - m.top > worst { worst = base.top - m.top; worstName = "\(e.name), \(o.rawValue)" }
        }
    }
    check("no trick reaches higher than the plain mug's steam, at the top of a hop, in any outfit", worst <= 0.3,
          String(format: "(highest: %@, %+.2f pt vs the steam)", worstName as NSString, worst))
}
// b. the fortune's flip, sampled along its real timeline, stays inside the bar (top and bottom), in every outfit
do {
    var worstTop = 99.0, worstBottom = -99.0
    for o in MugOutfit.allCases {
        for hp in [false, true] {
            let w = World(); let a = animator(w, seed: 61)
            a.wear(o); a.update(phase: .rest, progress: 0.1); a.headphonesConnected = hp; w.run(for: 2)
            a.readFortune()
            for _ in 0..<90 {
                w.run(for: 1.0 / 30)
                let m = edges { MascotArt.draw(a.currentPose, feet: CGPoint(x: 45, y: 40 + 24.5), height: 17) }   // the bar's top edge is y 40 here
                worstTop = min(worstTop, m.top - 40); worstBottom = max(worstBottom, m.bottom - 40)
            }
        }
    }
    check("the flip stays inside the 28pt bar, every outfit, with and without headphones", worstTop >= 0.4 && worstBottom <= 28,
          String(format: "(highest point %.2f pt below the top, lowest %.2f pt of 28)", worstTop, worstBottom))
}
// c. both hosts draw the same picture, for every effect and every label
do {
    var worst = 0.0
    var bars = effects.map { makeBar(.work, 0.4, $0.pose) } + effects.map { makeBar(.idle, 0, $0.pose) }
    let msg = makeBar(.rest, 0.2, P { $0.flip = .pi; $0.saucer = 1; $0.dots = 2 }); msg.say(Fortunes.all[0], for: 60); bars.append(msg)
    let nudge = makeBar(.work, 0.6, P { $0.mood = .suspicious; $0.wristTap = 0.5 }); nudge.say("👀 Focus!", for: 60); bars.append(nudge)
    for v in bars {
        let a = barPixels(v, flipped: false), b = barPixels(v, flipped: true)
        let n = a.bytesPerRow * a.pixelsHigh
        var t = 0.0
        for k in 0..<n { t += abs(Double(a.bitmapData![k]) - Double(b.bitmapData![k])) }
        worst = max(worst, t / Double(n))
    }
    check("bottom-up and top-down hosts draw the same bar for all \(bars.count) states", worst < 1.0, String(format: "(worst mean difference %.4f / 255)", worst))
}
// d. every line fits the bar at 13pt semibold, leaving the mug its place at the left end
do {
    let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
    let widest = Fortunes.all.max { width($0) < width($1) }!
    // running: the label ends 12pt from the right; the mug waits 18pt before it and never left of x 12
    let room: CGFloat = 330 - 12 - 18 - 12
    check("all \(Fortunes.all.count) fortunes fit beside the mug (at most \(Int(room)) pt)", width(widest) <= room,
          String(format: "(widest %.0f pt: \"%@\")", width(widest), widest as NSString))
    for s in ["☕ Tap the mug for your fortune", "☕ Reading your cup…", "👀 Focus!"] {
        check("\"\(s)\" fits", width(s) <= room, String(format: "(%.0f pt)", width(s)))
    }
    check("\"👀 Focus!\" is narrower than the countdown, so the mug never dashes for it",
          width("👀 Focus!") <= width("Focus 24:59"), String(format: "(%.0f vs %.0f pt)", width("👀 Focus!"), width("Focus 24:59")))
    check("there are at least 40 fortunes and no two alike", Fortunes.all.count >= 40 && Set(Fortunes.all).count == Fortunes.all.count,
          "(\(Fortunes.all.count))")
}
// e. the deck: no repeats until all are read, kept across launches, no repeat across the change of round either
do {
    let store = MemoryStore()
    var rs: UInt64 = 9
    let rnd: (Int) -> Int = { n in rs = rs &* 6364136223846793005 &+ 1442695040888963407; return Int((rs >> 33) % UInt64(n)) }
    let n = Fortunes.all.count
    var seen: [Int] = []
    for _ in 0..<(n / 2) { seen.append(memoryDeck(store, random: rnd).draw().index) }      // a new deck each time: a relaunch
    let deck = memoryDeck(store, random: rnd)
    for _ in (n / 2)..<n { seen.append(deck.draw().index) }
    check("one full round: every fortune once, even across relaunches", Set(seen).count == n && seen.count == n)
    var all = seen, backToBack = 0
    for _ in 0..<(n * 9) { all.append(deck.draw().index) }
    for k in 1..<all.count where all[k] == all[k - 1] { backToBack += 1 }
    var roundsOK = true
    for r in 0..<10 { roundsOK = roundsOK && Set(all[(r * n)..<((r + 1) * n)]).count == n }
    check("ten rounds: each round has them all, never the same one twice in a row", roundsOK && backToBack == 0)
}
// f. the fortune only on the first tap on the mug in a break, and the label's timing
do {
    let w = World(); let (v, e) = liveBar(w, seed: 71)
    v.deck = memoryDeck(random: { $0 / 2 })
    e.start(.rest); _ = barPixels(v)
    check("fortunes off (the default): no invitation, no fortune", !v.fortuneDue && v.labelLine(at: w.t).own)
    v.fortunesEnabled = true
    e.start(.work); check("focus: no fortune", !v.fortuneDue)
    e.stop(); check("idle: no fortune", !v.fortuneDue)
    e.start(.rest); _ = barPixels(v)
    w.run(for: 3.9)
    let invite = v.labelLine(at: w.t).text
    w.run(for: 0.2)
    let after = v.labelLine(at: w.t).text
    check("the break's first 4 s invite her to tap the mug, then the countdown", invite.contains("fortune") && after.hasPrefix("Break"),
          "(\"\(invite)\" -> \"\(after)\")")
    w.run(for: 6)
    let firstDue = v.fortuneDue
    let f = v.readFortune(); let r0 = w.t
    let secondDue = v.fortuneDue
    func say(_ dt: Double) -> String { v.labelLine(at: r0.addingTimeInterval(dt)).text }
    check("the first tap reads her fortune; a second tap in the same break does not", firstDue && !secondDue)
    check("\"Reading your cup…\" while it is upside down, then the fortune for 6 s, then the countdown",
          say(0.1).contains("Reading") && say(2.3).contains("Reading") && say(2.5) == Fortunes.all[f] && say(8.3) == Fortunes.all[f]
          && say(8.5).hasPrefix("Break"), "(\"\(say(0.1))\", \"\(say(2.5))\", \"\(say(8.5))\")")
    w.run(for: 1.0)
    v.mascot.dressUp(.glasses)                  // a later tap, mid-reading: the outfit waits for the cup to come back up
    w.run(for: 0.5)
    let midOutfit = v.mascot.outfit
    w.run(for: 2.0)
    check("a tap during the reading changes the outfit once the cup is upright", midOutfit == .none && v.mascot.outfit == .glasses)
    e.start(.rest); _ = barPixels(v)            // the next break
    check("the next break: the first tap reads a fortune again", v.fortuneDue)
    // the mug steps aside for a long fortune and comes back to the fill afterwards
    w.run(for: 10)
    e.start(.rest, at: w.t.addingTimeInterval(-0.6 * e.restLength)); _ = barPixels(v); w.run(for: 2); _ = barPixels(v)
    let before = v.mascot.displayX
    v.readFortune(); w.run(for: 3.5); _ = barPixels(v); w.run(for: 1.0); _ = barPixels(v)
    let aside = v.mascot.displayX
    w.run(for: 6); _ = barPixels(v); w.run(for: 1.0); _ = barPixels(v)
    let back = v.mascot.displayX, fill = 330 * CGFloat(e.progress) - 3     // where it rides: the fill's edge
    check("at 60% of a break the mug steps aside for the fortune, then rides the fill's edge again", aside < before - 60 && abs(back - fill) < 1.5,
          String(format: "(x %.0f -> %.0f while the fortune shows -> %.0f, the fill's edge at %.0f)", before, aside, back, fill))
}
// g. the invitation to blow: when it is true, the callback, the hint
do {
    let w = World(); let a = animator(w, seed: 81)
    var said: [(Double, Bool)] = []
    let t0 = w.t
    a.onWantsBlowChange = { said.append((w.t.timeIntervalSince(t0), $0)) }
    a.update(phase: .idle, progress: 0); w.run(for: 30)
    check("without invitesBlow (the default) it never wants a blow", said.isEmpty)
    a.invitesBlow = true
    a.paused = true; a.paused = false           // the bar opens
    let open = w.t.timeIntervalSince(t0)
    var hintSeen = 0, wantsAt14 = false
    for i in 0..<200 {
        w.run(for: 0.1)
        if a.currentPose.windHint != nil { hintSeen += 1 }
        if i == 139 { wantsAt14 = a.wantsBlow }
    }
    let after = a.wantsBlow, hintAfter = a.currentPose.windHint
    check("open + idle + awake: wantsBlow for 15 s, then not", wantsAt14 && !after && said.count == 2 && said[0].1 && !said[1].1
          && abs(said[0].0 - open) < 0.05 && abs(said[1].0 - open - 15) < 0.05,
          "(" + said.map { String(format: "%.2f s: %@", $0.0 - open, $0.1 ? "on" : "off") }.joined(separator: ", ") + ")")
    check("the wind hint drifts in now and then while it waits, and is gone afterwards", hintSeen > 10 && hintSeen < 80 && hintAfter == nil,
          "(\(hintSeen) of 150 samples)")
    // a blow ends the hint; a session ends the invitation; closing the bar ends it too
    a.paused = true; a.paused = false; w.run(for: 2)
    a.blown(strength: 0.8); w.run(for: 0.1)
    let squint = a.currentPose.mood == .squint && a.currentPose.gust != nil
    w.run(for: 3)
    var hintAfterBlow = false
    for _ in 0..<40 { w.run(for: 0.1); if a.currentPose.windHint != nil { hintAfterBlow = true } }
    check("she blew: squint, steam blown, no more hint (the mic may stay on for more blows)", squint && !hintAfterBlow && a.wantsBlow)
    a.update(phase: .work, progress: 0.01); w.run(for: 0.1)
    check("a session starts: wantsBlow off", !a.wantsBlow && said.last?.1 == false)
    a.update(phase: .idle, progress: 0); a.paused = true
    check("bar closed: wantsBlow off", !a.wantsBlow)
    a.paused = false; w.run(for: 0.1)
    let reopened = a.wantsBlow
    a.lowBattery = true; w.run(for: 13)
    check("bar reopened: on again; low battery naps at 12 s and the invitation ends with it", reopened && !a.wantsBlow)
    // a bar rebuilt without closing drops its mug mid-invitation: the microphone still hears "off"
    var heard: [Bool] = []
    do {
        let b = animator(w, seed: 72)
        b.invitesBlow = true; b.onWantsBlowChange = { heard.append($0) }
        b.update(phase: .idle, progress: 0); w.run(for: 1)
    }
    check("a mug dropped mid-invitation says off as it goes", heard == [true, false])
}
// h. the redraw budget: frames only while something moves, 30 fps at most, quiet again afterwards
do {
    func twin(_ seed: UInt64, _ body: (MascotAnimator, World) -> Void) -> (MascotAnimator, World) {
        let w = World(); let a = animator(w, seed: seed); a.update(phase: .work, progress: 0.4); a.follow(150); w.run(for: 3)
        body(a, w); return (a, w)
    }
    // typing at 25 keys a second for 10 s: puffs coalesced to 15/s, never more than 30 frames a second
    var starts = Set<Int>()
    let (_, wt) = twin(91) { a, w in
        a.onChange = {                          // the pose was just computed at w.t: each puff's start is w.t - its age
            w.changes.append(w.t)
            for p in a.currentPose.puffs { starts.insert(Int(((w.t.timeIntervalSince1970 - Double(p.age)) * 1000).rounded())) }
        }
        for _ in 0..<250 { w.run(for: 0.04); a.keystroke() }
        w.run(for: 30)
    }
    let (_, wq) = twin(91) { _, w in w.run(for: 10); w.run(for: 30) }
    let t3 = Date(timeIntervalSince1970: 1_800_000_003)
    let typing = wt.count(t3, t3.addingTimeInterval(10)), peakT = wt.peak(from: t3, to: t3.addingTimeInterval(10))
    let afterT = wt.count(t3.addingTimeInterval(11), t3.addingTimeInterval(40)), afterQ = wq.count(t3.addingTimeInterval(11), t3.addingTimeInterval(40))
    check("typing 25 keys/s: puffs coalesced to <= 15/s, frames <= 31/s", Double(starts.count) / 10 <= 15.5 && peakT <= 31,
          String(format: "(%.1f puffs/s, %d redraws in 10 s, peak %d/s)", Double(starts.count) / 10, typing, peakT))
    check("she stops typing: from 1 s later, exactly as quiet as a mug that never saw a key", afterT <= afterQ + 1,
          "(\(afterT) vs \(afterQ) redraws in the next 29 s)")
    // on fire with no keystrokes: the flicker is stop-motion, not 30 fps; it cools and stops 3 s after the last call
    let (af, wf) = twin(92) { a, w in for _ in 0..<10 { a.onFire(); w.run(for: 0.5) } }
    let (_, wn) = twin(92) { _, w in w.run(for: 5) }
    let fireRate = Double(wf.count(t3, t3.addingTimeInterval(5)) - wn.count(t3, t3.addingTimeInterval(5))) / 5
    let burning = af.currentPose.fire > 0
    wf.run(for: 2.6)                            // the last call was at 4.5 s: 3.1 s ago
    let out = af.currentPose.fire == 0 && af.currentPose.mood != .excited
    check("on fire: a stop-motion flicker (~8 extra redraws/s, not 30), out 3 s after the last onFire()", fireRate <= 10 && burning && out,
          String(format: "(%.1f extra redraws/s while burning)", fireRate))
    // each one-shot: its frames, then back to the event-driven quiet
    for (name, limit, act) in [("focus nudge (2 s)", 64, { (a: MascotAnimator) in a.focusNudge() }),
                               ("gust (1.2 s)", 45, { (a: MascotAnimator) in a.blown(strength: 1) }),
                               ("wince", 14, { (a: MascotAnimator) in a.wince() }),
                               ("wink", 3, { (a: MascotAnimator) in a.wink() }),
                               ("paste clone (0.9 s)", 30, { (a: MascotAnimator) in a.pasteClone() }),
                               ("caps lock on", 2, { (a: MascotAnimator) in a.capsLock = true })] as [(String, Int, (MascotAnimator) -> Void)] {
        let (_, w1) = twin(93) { a, w in act(a); w.run(for: 4) }
        let (_, w0) = twin(93) { _, w in w.run(for: 4) }
        let extra = w1.count(t3, t3.addingTimeInterval(4)) - w0.count(t3, t3.addingTimeInterval(4))
        check("\(name): \(extra) extra redraws (limit \(limit)), peak \(w1.peak(from: t3, to: t3.addingTimeInterval(4)))/s",
              extra <= limit && w1.peak(from: t3, to: t3.addingTimeInterval(4)) <= 31)
    }
    // the fortune: frames while it turns, only the dots while it waits upside down
    let (_, wr) = twin(94) { a, w in a.update(phase: .rest, progress: 0.1); w.run(for: 1); a.readFortune(); w.run(for: 5) }
    let r0 = Date(timeIntervalSince1970: 1_800_000_004)
    let wait = wr.count(r0.addingTimeInterval(0.7), r0.addingTimeInterval(1.99))
    check("the reading: frames while it turns; while it waits upside down only the dots (\(wait) redraws in 1.3 s)",
          wait <= 6 && wr.peak(from: r0, to: r0.addingTimeInterval(4)) <= 31)
    // paused: nothing at all, whatever is called
    let (ap, wp) = twin(95) { a, w in a.paused = true; w.run(for: 1) }
    let n0 = wp.changes.count
    ap.keystroke(); ap.onFire(); ap.wince(); ap.wink(); ap.pasteClone(); ap.focusNudge(); ap.blown(strength: 1); ap.readFortune(); ap.capsLock = true
    wp.run(for: 60)
    check("paused (bar hidden): no redraws whatever happens", wp.changes.count == n0)
}
// h2. at the very start of a session the mug stands at the bar's left end: the watch arm and the fire's streak
// must not be cut off there (the mug steps right for them, then back)
do {
    func leftmost(_ v: PomodoroView) -> Double {
        edges { MascotArt.draw(v.mascot.currentPose, feet: CGPoint(x: 40 + v.mascot.displayX, y: 60), height: 17) }.left - 40
    }
    for (name, act) in [("focus nudge", { (v: PomodoroView) in v.focusNudge() }),
                        ("on fire", { (v: PomodoroView) in v.mascot.onFire() })] as [(String, (PomodoroView) -> Void)] {
        let w = World(); let (v, e) = liveBar(w, seed: 111)
        e.start(.work, at: w.t)
        _ = barPixels(v); w.run(for: 2); _ = barPixels(v)
        let x0 = v.mascot.displayX
        act(v)
        var worst = 99.0, stepping = 99.0                                 // stepping: the first 0.2 s, while it moves over
        for i in 0..<45 { w.run(for: 1.0 / 30); _ = barPixels(v); if i < 6 { stepping = min(stepping, leftmost(v)) } else { worst = min(worst, leftmost(v)) } }
        for _ in 0..<12 { w.run(for: 0.5); _ = barPixels(v) }            // over, and back to the left end
        check("\(name) at the bar's left end: inside the bar once the mug has stepped right (0.2 s), then it goes back",
              worst >= 0 && stepping >= -3.5 && v.mascot.displayX == x0,
              String(format: "(leftmost pixel %.2f pt, %.2f pt while stepping; the mug at %.0f -> %.0f)", worst, stepping, x0, v.mascot.displayX))
    }
}
// i. her headphones never touch the outfit she picked
do {
    let key = Wardrobe.key
    let saved = UserDefaults.standard.object(forKey: key)
    Wardrobe.enabled = true
    Wardrobe.current = .surgeon
    let w = World(); let a = animator(w, seed: 101)
    a.wear(.surgeon); a.update(phase: .idle, progress: 0); w.run(for: 2)
    a.headphonesConnected = true
    w.run(for: 0.1); let early = a.currentPose.headphones
    w.run(for: 0.2); let on = a.currentPose.headphones, sparkling = a.currentSparkleAge != nil
    w.run(for: 2)
    let keptOn = a.currentPose.headphones && a.outfit == .surgeon && a.currentPose.outfit == .surgeon
    a.dressUp(.stethoscope); w.run(for: 1.5)
    let changed = a.currentPose.headphones && a.outfit == .stethoscope
    a.headphonesConnected = false; w.run(for: 1.5)
    let off = !a.currentPose.headphones && a.outfit == .stethoscope
    check("they go on at the top of the hop, with sparkles", !early && on && sparkling)
    check("the outfit underneath is untouched, and a new outfit goes on under them", keptOn && changed && off)
    check("Wardrobe (what the greeting and Mug Run wear, and what is saved) never changed",
          Wardrobe.current == .surgeon && (UserDefaults.standard.object(forKey: key) as? String) == (saved as? String))
    a.paused = true; w.run(for: 1); let n0 = w.changes.count
    a.headphonesConnected = true
    let hiddenOn = a.currentPose.headphones
    w.run(for: 30)
    check("connected while the bar is hidden: simply on, no hop, no frames", hiddenOn && w.changes.count <= n0 + 1)
    Wardrobe.enabled = false; Wardrobe.current = .none
}

print(failures == 0 ? "\nMUG TRICKS OK" : "\n\(failures) CHECK(S) FAILED")
